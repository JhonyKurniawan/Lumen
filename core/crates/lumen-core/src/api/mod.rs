pub mod dto;

use std::collections::{BTreeMap, HashMap, HashSet};
use std::path::PathBuf;
use std::sync::{Arc, OnceLock, RwLock};

use flutter_rust_bridge::frb;
use lumen_download::{
    default_download_dir, run_auto_delete, DownloadManager, SourceResolver, SystemClock,
};
use lumen_ext_host::HostError;
use lumen_hub::{
    discover_hubs, HubClient, HubServer, PairedHubCredentials, PairingQrPayload,
    RemoteDownloadRequest,
};
use lumen_model::{
    AccountHistoryItem, Episode, ExtensionErrorKind, ExtensionManifest, HomeSection, IdInput,
    LoginInfo, MediaDetails, MediaRef, Page, PageInput, PushProgressInput, ScheduleDay,
    SearchInput, VideoSource,
};
use lumen_sync::{load_clock, HlcClock};

use crate::backup;
use crate::extensions::{CoreError, ExtensionManager};
use crate::hub::{self, HubClientState};
use crate::library::{self, now_ms, parse_kind, CategoryFilter, DownloadFilter, LibrarySort};
use crate::playback;
use crate::schedule::{self, SchedulePoller};
use crate::session::{self, AccountExtensionInfo, SessionTracker};
use crate::settings;
use dto::*;

struct ExtSourceResolver(Arc<ExtensionManager>);

impl SourceResolver for ExtSourceResolver {
    fn resolve_sources(
        &self,
        media: &MediaRef,
        episode: &Episode,
    ) -> Result<Vec<VideoSource>, String> {
        self.0
            .call_extension(
                &media.source_id,
                "videos",
                &IdInput {
                    id: episode.id.clone(),
                },
            )
            .map_err(|e| e.to_string())
    }
}

struct CoreRuntime {
    app_dir: PathBuf,
    db_path: PathBuf,
    device_id: String,
    clock: Arc<HlcClock>,
    extensions: Arc<ExtensionManager>,
    downloads: DownloadManager,
    hub_server: RwLock<Option<HubServer>>,
    hub_client: RwLock<Option<HubClientState>>,
    scheduler: SchedulePoller,
    sessions: SessionTracker,
}

static RUNTIME: OnceLock<RwLock<Option<Arc<CoreRuntime>>>> = OnceLock::new();

fn runtime_cell() -> &'static RwLock<Option<Arc<CoreRuntime>>> {
    RUNTIME.get_or_init(|| RwLock::new(None))
}

fn runtime() -> Result<Arc<CoreRuntime>, String> {
    let guard = runtime_cell()
        .read()
        .map_err(|_| "gagal membaca state core".to_string())?;
    guard
        .as_ref()
        .map(Arc::clone)
        .ok_or_else(|| "core belum diinisialisasi; panggil init_core terlebih dahulu".to_string())
}

pub(crate) fn active_doh_proxy_url() -> Option<String> {
    let rt = runtime().ok()?;
    rt.extensions.net().playback_http_proxy()
}

/// Synchronously stops the active PC Hub server and drops the in-process core runtime
/// so the TCP port and SQLite handles are released cleanly during tray <-> UI handoff.
pub(crate) fn stop_runtime_for_handoff() {
    if let Ok(mut guard) = runtime_cell().write() {
        if let Some(rt) = guard.take() {
            if let Ok(mut hub_guard) = rt.hub_server.write() {
                *hub_guard = None;
            }
            if let Ok(mut client_guard) = rt.hub_client.write() {
                *client_guard = None;
            }
        }
    }
}

#[frb(sync)]
pub fn core_version() -> String {
    format!("Lumen Core v{}", env!("CARGO_PKG_VERSION"))
}

#[frb(sync)]
pub fn db_schema_version() -> i64 {
    lumen_db::migrations::latest_version()
}

pub fn init_core(app_dir: String) -> Result<(), String> {
    let dir = PathBuf::from(&app_dir);
    let db_path = dir.join("lumen.db");
    let extensions = Arc::new(ExtensionManager::new(&dir).map_err(|e| e.to_string())?);
    let all_settings = settings::get_all_settings(&db_path).unwrap_or_default();
    let dns_cfg = lumen_net::doh::DnsConfig::from_setting(
        all_settings
            .get("dns_provider")
            .map(String::as_str)
            .unwrap_or("system"),
        all_settings.get("dns_custom_url").map(String::as_str),
    );
    extensions.net().set_dns_config(dns_cfg);
    for (k, v) in &all_settings {
        if let Some(ext_id) = k.strip_prefix("ext_ua:") {
            extensions.net().set_extension_user_agent(ext_id, Some(v));
        } else if let Some(ext_id) = k.strip_prefix("ext_wv_verified:") {
            extensions
                .net()
                .set_extension_webview_verified(ext_id, v == "true");
        }
    }
    let dl_dir = all_settings
        .get("dl_dir")
        .filter(|s| !s.trim().is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| default_download_dir(&dir));
    let resolver: Arc<dyn SourceResolver> = Arc::new(ExtSourceResolver(Arc::clone(&extensions)));
    let downloads =
        DownloadManager::new(db_path.clone(), dl_dir, extensions.net().clone(), resolver);
    let _ = downloads.resume_incomplete();
    if all_settings
        .get("dl_auto_delete")
        .is_some_and(|v| v == "true")
    {
        let days = all_settings
            .get("dl_auto_delete_days")
            .and_then(|v| v.parse::<u32>().ok())
            .unwrap_or(7);
        let _ = run_auto_delete(&db_path, days, &SystemClock);
    }

    let device_id = hub::ensure_device_id(&db_path);
    let clock =
        Arc::new(load_clock(&db_path, &device_id).unwrap_or_else(|_| HlcClock::new(&device_id)));
    let hub_server =
        hub::maybe_start_desktop_hub(&dir, &db_path, downloads.clone(), Arc::clone(&clock));
    let scheduler = SchedulePoller::start_desktop(db_path.clone(), Arc::clone(&extensions));

    let rt = Arc::new(CoreRuntime {
        db_path,
        app_dir: dir,
        device_id,
        clock,
        extensions,
        downloads,
        hub_server: RwLock::new(hub_server),
        hub_client: RwLock::new(None),
        scheduler,
        sessions: SessionTracker::default(),
    });
    let mut guard = runtime_cell()
        .write()
        .map_err(|_| "gagal menyimpan state core".to_string())?;
    if let Some(prev) = guard.take() {
        prev.scheduler.shutdown();
        prev.downloads.shutdown();
    }
    *guard = Some(rt);
    Ok(())
}

// --- Repos & Extensions ---

pub fn list_repos() -> Result<Vec<RepoDto>, String> {
    let rt = runtime()?;
    rt.extensions
        .list_repos()
        .map(|v| v.into_iter().map(Into::into).collect())
        .map_err(|e| e.to_string())
}

pub fn add_repo(url: String) -> Result<RepoDto, String> {
    let rt = runtime()?;
    rt.extensions
        .add_repo(&url)
        .map(Into::into)
        .map_err(|e| e.to_string())
}

pub fn list_available_extensions() -> Result<Vec<AvailableExtensionDto>, String> {
    let rt = runtime()?;
    let mut out = Vec::new();
    let mut seen_ids = HashSet::new();

    let hub_client = rt
        .hub_client
        .read()
        .ok()
        .and_then(|g| g.as_ref().map(|s| s.client.clone()));
    if let Some(cli) = hub_client {
        if let Ok(Some(catalog)) = cli.extensions_index() {
            let hub_repo_url = format!("hub://{}", cli.credentials().pc_name);
            for entry in catalog.extensions {
                if seen_ids.insert(entry.id.clone()) {
                    out.push(AvailableExtensionDto::from((hub_repo_url.clone(), entry)));
                }
            }
        }
    }

    let manual = rt.extensions.list_available().map_err(|e| e.to_string())?;
    for (repo_url, entry) in manual {
        if seen_ids.insert(entry.id.clone()) {
            out.push(AvailableExtensionDto::from((repo_url, entry)));
        }
    }
    Ok(out)
}

pub fn list_installed_extensions() -> Result<Vec<InstalledExtensionDto>, String> {
    let rt = runtime()?;
    rt.extensions
        .list_installed()
        .map(|v| v.into_iter().map(Into::into).collect())
        .map_err(|e| e.to_string())
}

pub fn install_extension(ext_id: String) -> Result<InstalledExtensionDto, String> {
    let rt = runtime()?;
    let hub_client = rt
        .hub_client
        .read()
        .ok()
        .and_then(|g| g.as_ref().map(|s| s.client.clone()));
    if let Some(cli) = hub_client {
        if let Ok(Some(catalog)) = cli.extensions_index() {
            if let Some(entry) = catalog.extensions.into_iter().find(|e| e.id == ext_id) {
                let all = settings::get_all_settings(&rt.db_path).unwrap_or_default();
                let incoming_key = catalog.public_key.trim();
                if let Some(stored) = all.get("hub_ext_pubkey").filter(|s| !s.trim().is_empty()) {
                    if !stored.eq_ignore_ascii_case(incoming_key) {
                        return Err(
                            "kunci publik ekstensi PC Hub berubah dari kunci yang tersimpan (TOFU ditolak)"
                                .to_string(),
                        );
                    }
                } else if !incoming_key.is_empty() {
                    let _ = settings::set_setting(&rt.db_path, "hub_ext_pubkey", incoming_key);
                }
                let wasm_bytes = cli
                    .download_extension_wasm(&ext_id)
                    .map_err(|e| e.to_string())?;
                let hub_repo_url = format!("hub://{}", cli.credentials().pc_name);
                return rt
                    .extensions
                    .install_from_bytes(&hub_repo_url, incoming_key, entry, &wasm_bytes)
                    .map(Into::into)
                    .map_err(|e| e.to_string());
            }
        }
    }
    rt.extensions
        .install_or_update(&ext_id)
        .map(Into::into)
        .map_err(|e| e.to_string())
}

pub fn uninstall_extension(ext_id: String) -> Result<(), String> {
    let rt = runtime()?;
    rt.extensions.uninstall(&ext_id).map_err(|e| e.to_string())
}

pub fn set_extension_enabled(ext_id: String, enabled: bool) -> Result<(), String> {
    let rt = runtime()?;
    rt.extensions
        .set_enabled(&ext_id, enabled)
        .map_err(|e| e.to_string())
}

pub fn set_extension_setting(ext_id: String, key: String, value: String) -> Result<(), String> {
    let rt = runtime()?;
    rt.extensions
        .set_setting(&ext_id, &key, &value)
        .map_err(|e| e.to_string())
}

// --- Browse & Search ---

pub fn ext_home(ext_id: String, page: u32) -> Result<Vec<HomeSectionDto>, String> {
    let rt = runtime()?;
    let sections: Vec<HomeSection> = rt
        .extensions
        .call_extension(&ext_id, "home", &PageInput { page: page.max(1) })
        .map_err(|e| e.to_string())?;
    Ok(sections.into_iter().map(Into::into).collect())
}

pub fn ext_popular(ext_id: String, page: u32) -> Result<MediaPageDto, String> {
    let rt = runtime()?;
    let res: Page<MediaRef> = rt
        .extensions
        .call_extension(&ext_id, "popular", &PageInput { page: page.max(1) })
        .map_err(|e| e.to_string())?;
    Ok(res.into())
}

pub fn ext_latest(ext_id: String, page: u32) -> Result<MediaPageDto, String> {
    let rt = runtime()?;
    let res: Page<MediaRef> = rt
        .extensions
        .call_extension(&ext_id, "latest", &PageInput { page: page.max(1) })
        .map_err(|e| e.to_string())?;
    Ok(res.into())
}

pub fn ext_filters(ext_id: String) -> Result<Vec<FilterDefDto>, String> {
    let rt = runtime()?;
    match rt
        .extensions
        .call_extension::<_, Vec<lumen_model::FilterDef>>(
            &ext_id,
            "filters",
            &serde_json::json!({}),
        ) {
        Ok(defs) => Ok(defs.into_iter().map(Into::into).collect()),
        Err(crate::extensions::CoreError::Host(lumen_ext_host::HostError::Extension(ext_err)))
            if ext_err.kind == lumen_model::ExtensionErrorKind::Unsupported =>
        {
            Ok(Vec::new())
        }
        Err(e) => Err(e.to_string()),
    }
}

pub fn ext_search(ext_id: String, query: String, page: u32) -> Result<MediaPageDto, String> {
    ext_search_filtered(ext_id, query, HashMap::new(), page)
}

pub fn ext_search_filtered(
    ext_id: String,
    query: String,
    filters: HashMap<String, String>,
    page: u32,
) -> Result<MediaPageDto, String> {
    let rt = runtime()?;
    let btree: BTreeMap<String, String> = filters
        .into_iter()
        .filter(|(k, v)| !k.trim().is_empty() && !v.trim().is_empty())
        .collect();
    let res: Page<MediaRef> = rt
        .extensions
        .call_extension(
            &ext_id,
            "search",
            &SearchInput {
                query,
                filters: btree,
                page: page.max(1),
            },
        )
        .map_err(|e| e.to_string())?;
    Ok(res.into())
}

pub fn search_global(kind: String, query: String) -> Result<Vec<GlobalSearchGroupDto>, String> {
    let rt = runtime()?;
    let target_kind = parse_kind(&kind);
    let installed = rt.extensions.list_installed().map_err(|e| e.to_string())?;
    let mut groups = Vec::new();
    for ext in installed {
        if !ext.enabled || !ext.kinds.contains(&target_kind) {
            continue;
        }
        let res: Result<Page<MediaRef>, _> = rt.extensions.call_extension(
            &ext.id,
            "search",
            &SearchInput {
                query: query.clone(),
                filters: BTreeMap::new(),
                page: 1,
            },
        );
        match res {
            Ok(page) => groups.push(GlobalSearchGroupDto {
                source_id: ext.id,
                source_name: ext.name,
                items: page.items.into_iter().map(Into::into).collect(),
                has_next: Some(page.has_next),
                error: None,
            }),
            Err(err) => groups.push(GlobalSearchGroupDto {
                source_id: ext.id,
                source_name: ext.name,
                items: Vec::new(),
                has_next: Some(false),
                error: Some(err.to_string()),
            }),
        }
    }
    Ok(groups)
}

pub fn ext_details(ext_id: String, media_id: String) -> Result<MediaDetailsDto, String> {
    let rt = runtime()?;
    let details: MediaDetails = rt
        .extensions
        .call_extension(&ext_id, "details", &IdInput { id: media_id })
        .map_err(|e| e.to_string())?;
    let _ = library::upsert_media(&rt.db_path, &details.reference, Some(&details));
    Ok(details.into())
}

pub fn ext_episodes(ext_id: String, media_id: String) -> Result<Vec<EpisodeDto>, String> {
    let rt = runtime()?;
    let episodes: Vec<Episode> = rt
        .extensions
        .call_extension(
            &ext_id,
            "episodes",
            &IdInput {
                id: media_id.clone(),
            },
        )
        .map_err(|e| e.to_string())?;
    schedule::record_observed_episodes(&rt.db_path, &ext_id, &media_id, &episodes);
    let _ = library::cache_episodes_for_media(&rt.db_path, &ext_id, &media_id, &episodes);
    Ok(episodes.into_iter().map(Into::into).collect())
}

pub fn ext_related(ext_id: String, media_id: String) -> Result<Vec<MediaRefDto>, String> {
    let rt = runtime()?;
    let items: Vec<MediaRef> = rt
        .extensions
        .call_extension(&ext_id, "related", &IdInput { id: media_id })
        .map_err(|e| e.to_string())?;
    Ok(items.into_iter().map(Into::into).collect())
}

pub fn ext_schedule(ext_id: String) -> Result<Vec<ScheduleDayDto>, String> {
    let rt = runtime()?;
    let days: Vec<ScheduleDay> = rt
        .extensions
        .call_extension(&ext_id, "schedule", &serde_json::json!({}))
        .map_err(|e| e.to_string())?;
    Ok(days.into_iter().map(Into::into).collect())
}

pub fn ext_videos(ext_id: String, episode_id: String) -> Result<Vec<VideoSourceDto>, String> {
    let rt = runtime()?;
    let sources: Vec<VideoSource> = rt
        .extensions
        .call_extension(&ext_id, "videos", &IdInput { id: episode_id })
        .map_err(|e| e.to_string())?;
    Ok(sources.into_iter().map(Into::into).collect())
}

// --- Library & Categories ---

pub fn get_library(
    kind: String,
    category_mode: String,
    category_id: Option<i64>,
    sort: String,
    download_filter: String,
    source_filter: Option<String>,
) -> Result<LibraryViewDto, String> {
    let rt = runtime()?;
    let cat_filter = match category_mode.as_str() {
        "favorit" => CategoryFilter::Favorit,
        "category" => match category_id {
            Some(cid) => CategoryFilter::Category(cid),
            None => CategoryFilter::All,
        },
        _ => CategoryFilter::All,
    };
    let sort_enum = match sort.as_str() {
        "added" => LibrarySort::Added,
        "watched" => LibrarySort::Watched,
        _ => LibrarySort::Name,
    };
    let dl_enum = match download_filter.as_str() {
        "downloaded" => DownloadFilter::Downloaded,
        "not_downloaded" => DownloadFilter::NotDownloaded,
        _ => DownloadFilter::All,
    };
    library::query_library(
        &rt.db_path,
        parse_kind(&kind),
        &cat_filter,
        sort_enum,
        dl_enum,
        source_filter.as_deref(),
    )
    .map(Into::into)
    .map_err(|e| e.to_string())
}

pub fn list_categories(kind: String) -> Result<Vec<CategoryDto>, String> {
    let rt = runtime()?;
    library::list_categories(&rt.db_path, parse_kind(&kind))
        .map(|v| v.into_iter().map(Into::into).collect())
        .map_err(|e| e.to_string())
}

pub fn create_category(kind: String, name: String) -> Result<CategoryDto, String> {
    let rt = runtime()?;
    let k = parse_kind(&kind);
    let cat = library::create_category(&rt.db_path, k, &name).map_err(|e| e.to_string())?;
    hub::record_category_change(
        &rt.db_path,
        &rt.clock,
        k.as_str(),
        &cat.name,
        cat.sort_order,
        false,
    );
    Ok(cat.into())
}

pub fn rename_category(category_id: i64, new_name: String) -> Result<(), String> {
    let rt = runtime()?;
    let old = hub::lookup_category_meta(&rt.db_path, category_id);
    library::rename_category(&rt.db_path, category_id, &new_name).map_err(|e| e.to_string())?;
    if let Some((kind_s, old_name, sort_order)) = old {
        hub::record_category_change(&rt.db_path, &rt.clock, &kind_s, &old_name, sort_order, true);
        hub::record_category_change(
            &rt.db_path,
            &rt.clock,
            &kind_s,
            new_name.trim(),
            sort_order,
            false,
        );
    }
    Ok(())
}

pub fn delete_category(category_id: i64) -> Result<(), String> {
    let rt = runtime()?;
    let old = hub::lookup_category_meta(&rt.db_path, category_id);
    library::delete_category(&rt.db_path, category_id).map_err(|e| e.to_string())?;
    if let Some((kind_s, old_name, sort_order)) = old {
        hub::record_category_change(&rt.db_path, &rt.clock, &kind_s, &old_name, sort_order, true);
    }
    Ok(())
}

pub fn reorder_categories(kind: String, ordered_ids: Vec<i64>) -> Result<(), String> {
    let rt = runtime()?;
    let parsed_kind = parse_kind(&kind);
    library::reorder_categories(&rt.db_path, parsed_kind, &ordered_ids)
        .map_err(|e| e.to_string())?;
    if let Ok(cats) = library::list_categories(&rt.db_path, parsed_kind) {
        for c in cats {
            hub::record_category_change(
                &rt.db_path,
                &rt.clock,
                c.kind.as_str(),
                &c.name,
                c.sort_order,
                false,
            );
        }
    }
    Ok(())
}

pub fn add_to_library(media: MediaRefDto, category_ids: Vec<i64>) -> Result<i64, String> {
    let rt = runtime()?;
    let m = media.into_model();
    let id = library::add_to_library(&rt.db_path, &m, &category_ids).map_err(|e| e.to_string())?;
    hub::record_library_entry_change(&rt.db_path, &rt.clock, &m.source_id, &m.id, false);
    Ok(id)
}

pub fn set_media_categories(
    source_id: String,
    remote_id: String,
    category_ids: Vec<i64>,
) -> Result<(), String> {
    let rt = runtime()?;
    library::set_media_categories(&rt.db_path, &source_id, &remote_id, &category_ids)
        .map_err(|e| e.to_string())?;
    hub::record_library_entry_change(&rt.db_path, &rt.clock, &source_id, &remote_id, false);
    Ok(())
}

pub fn get_media_library_categories(
    source_id: String,
    remote_id: String,
) -> Result<Option<Vec<i64>>, String> {
    let rt = runtime()?;
    library::get_media_library_categories(&rt.db_path, &source_id, &remote_id)
        .map_err(|e| e.to_string())
}

pub fn remove_from_library(
    source_id: String,
    remote_id: String,
    delete_files: bool,
) -> Result<(), String> {
    let rt = runtime()?;
    library::remove_from_library(&rt.db_path, &source_id, &remote_id, delete_files)
        .map_err(|e| e.to_string())?;
    hub::record_library_entry_change(&rt.db_path, &rt.clock, &source_id, &remote_id, true);
    Ok(())
}

pub fn get_continue_watching(kind: String) -> Result<Vec<ContinueWatchingDto>, String> {
    let rt = runtime()?;
    library::continue_watching(&rt.db_path, parse_kind(&kind))
        .map(|v| v.into_iter().map(Into::into).collect())
        .map_err(|e| e.to_string())
}

pub fn get_media_episode_progress(
    source_id: String,
    remote_id: String,
) -> Result<Vec<EpisodeProgressDto>, String> {
    let rt = runtime()?;
    library::get_media_episode_progress(&rt.db_path, &source_id, &remote_id)
        .map(|v| v.into_iter().map(Into::into).collect())
        .map_err(|e| e.to_string())
}

pub fn get_local_history(kind: String, page: u32) -> Result<Vec<HistoryEntryDto>, String> {
    let rt = runtime()?;
    library::local_history(&rt.db_path, parse_kind(&kind), page.max(1))
        .map(|v| v.into_iter().map(Into::into).collect())
        .map_err(|e| e.to_string())
}

pub fn list_library_keys() -> Result<Vec<String>, String> {
    let rt = runtime()?;
    library::list_library_keys(&rt.db_path).map_err(|e| e.to_string())
}

pub fn get_cached_media_bundle(
    source_id: String,
    remote_id: String,
) -> Result<CachedMediaBundleDto, String> {
    let rt = runtime()?;
    library::get_cached_media_bundle(&rt.db_path, &source_id, &remote_id)
        .map(Into::into)
        .map_err(|e| e.to_string())
}

pub fn find_library_duplicates(
    media: MediaRefDto,
    extra_titles: Vec<String>,
    synopsis: Option<String>,
) -> Result<Vec<LibraryDuplicateMatchDto>, String> {
    let rt = runtime()?;
    let m = media.into_model();
    crate::duplicate::find_library_duplicates(&rt.db_path, &m, &extra_titles, synopsis.as_deref())
        .map(|v| v.into_iter().map(Into::into).collect())
        .map_err(|e| e.to_string())
}

// --- Playback, Progress & Skip Marks ---

pub fn resolve_playback(
    media: MediaRefDto,
    episode: EpisodeDto,
) -> Result<PlaybackResolutionDto, String> {
    let rt = runtime()?;
    let m = media.into_model();
    let ep = episode.into_model();
    playback::resolve_playback_with_hub(&rt.db_path, &rt.extensions, &m, &ep, || {
        hub::resolve_hub_source(&rt.hub_client, &m, &ep)
    })
    .map(Into::into)
    .map_err(|e| e.to_string())
}

pub fn save_progress(
    media: MediaRefDto,
    episode: EpisodeDto,
    position_ms: i64,
    duration_ms: i64,
) -> Result<(), String> {
    let rt = runtime()?;
    let m = media.into_model();
    let ep = episode.into_model();
    playback::save_progress(
        &rt.db_path,
        &m,
        &ep,
        position_ms,
        duration_ms,
        &rt.device_id,
    )
    .map_err(|e| e.to_string())?;
    hub::record_progress_sync(&rt.db_path, &rt.clock, &m, &ep, position_ms, duration_ms);
    Ok(())
}

pub fn save_skip_mark(
    source_id: String,
    remote_id: String,
    intro_start_ms: Option<i64>,
    intro_end_ms: Option<i64>,
    outro_start_ms: Option<i64>,
) -> Result<(), String> {
    let rt = runtime()?;
    playback::save_skip_mark(
        &rt.db_path,
        &source_id,
        &remote_id,
        intro_start_ms,
        intro_end_ms,
        outro_start_ms,
    )
    .map_err(|e| e.to_string())?;
    hub::record_skip_mark_sync(&rt.db_path, &rt.clock, &source_id, &remote_id);
    Ok(())
}

// --- Downloads ---

pub fn enqueue_download(
    media: MediaRefDto,
    episode: EpisodeDto,
    quality: Option<String>,
    server: Option<String>,
    target_override: Option<String>,
) -> Result<DownloadItemDto, String> {
    let rt = runtime()?;
    let m = media.into_model();
    let ep = episode.into_model();

    let all_settings = settings::get_all_settings(&rt.db_path).unwrap_or_default();
    let away_mode = all_settings
        .get("dl_where_away")
        .map(String::as_str)
        .unwrap_or("queue");
    let hub_enabled = hub::is_hub_enabled(&rt.db_path);
    let has_paired_hub = hub_enabled
        && (rt.hub_client.read().map(|g| g.is_some()).unwrap_or(false)
            || all_settings
                .get("hub_paired_host")
                .is_some_and(|s| !s.trim().is_empty()));

    let effective_target = match target_override.as_deref() {
        Some(t) => t,
        None if cfg!(target_os = "android") && has_paired_hub => all_settings
            .get("dl_where_lan")
            .map(String::as_str)
            .unwrap_or("pc"),
        None => "local",
    };

    match effective_target {
        "waiting_pc" => rt
            .downloads
            .enqueue_waiting_pc(&m, &ep, quality.as_deref(), server.as_deref())
            .map(Into::into)
            .map_err(|e| e.to_string()),
        "pc" if has_paired_hub => {
            let client_opt = rt
                .hub_client
                .read()
                .ok()
                .and_then(|g| g.as_ref().map(|s| s.client.clone()));
            if let Some(client) = client_opt {
                let req = RemoteDownloadRequest {
                    media: m.clone(),
                    episode: ep.clone(),
                    quality: quality.clone(),
                    server: server.clone(),
                };
                if let Ok(remote_item) = client.request_download(&req) {
                    let mut dto: DownloadItemDto = remote_item.into();
                    dto.id = -dto.id.abs();
                    dto.location = "pc".to_string();
                    return Ok(dto);
                }
            }
            if away_mode == "hp" && cfg!(target_os = "android") {
                rt.downloads
                    .enqueue(&m, &ep, quality.as_deref(), server.as_deref())
                    .map(Into::into)
                    .map_err(|e| e.to_string())
            } else {
                rt.downloads
                    .enqueue_waiting_pc(&m, &ep, quality.as_deref(), server.as_deref())
                    .map(Into::into)
                    .map_err(|e| e.to_string())
            }
        }
        _ => rt
            .downloads
            .enqueue(&m, &ep, quality.as_deref(), server.as_deref())
            .map(Into::into)
            .map_err(|e| e.to_string()),
    }
}

pub fn list_downloads(kind: Option<String>) -> Result<Vec<DownloadItemDto>, String> {
    let rt = runtime()?;
    let parsed_kind = kind.as_deref().map(parse_kind);
    rt.downloads
        .list_downloads(parsed_kind)
        .map(|v| v.into_iter().map(Into::into).collect())
        .map_err(|e| e.to_string())
}

pub fn pause_download(download_id: i64) -> Result<(), String> {
    let rt = runtime()?;
    if download_id < 0 {
        let cli = rt
            .hub_client
            .read()
            .map_err(|_| "gagal membaca koneksi hub".to_string())?
            .as_ref()
            .map(|s| s.client.clone())
            .ok_or_else(|| "PC Hub tidak terhubung".to_string())?;
        return cli.pause_download(-download_id).map_err(|e| e.to_string());
    }
    rt.downloads.pause(download_id).map_err(|e| e.to_string())
}

pub fn resume_download(download_id: i64) -> Result<(), String> {
    let rt = runtime()?;
    if download_id < 0 {
        let cli = rt
            .hub_client
            .read()
            .map_err(|_| "gagal membaca koneksi hub".to_string())?
            .as_ref()
            .map(|s| s.client.clone())
            .ok_or_else(|| "PC Hub tidak terhubung".to_string())?;
        return cli.resume_download(-download_id).map_err(|e| e.to_string());
    }
    rt.downloads.resume(download_id).map_err(|e| e.to_string())
}

pub fn cancel_download(download_id: i64) -> Result<(), String> {
    let rt = runtime()?;
    if download_id < 0 {
        let cli = rt
            .hub_client
            .read()
            .map_err(|_| "gagal membaca koneksi hub".to_string())?
            .as_ref()
            .map(|s| s.client.clone())
            .ok_or_else(|| "PC Hub tidak terhubung".to_string())?;
        return cli.cancel_download(-download_id).map_err(|e| e.to_string());
    }
    rt.downloads.cancel(download_id).map_err(|e| e.to_string())
}

pub fn get_downloaded_episodes(
    source_id: String,
    remote_id: String,
) -> Result<Vec<String>, String> {
    let rt = runtime()?;
    rt.downloads
        .downloaded_episode_ids(&source_id, &remote_id)
        .map_err(|e| e.to_string())
}

pub fn has_downloaded_files(source_id: String, remote_id: String) -> Result<bool, String> {
    let rt = runtime()?;
    rt.downloads
        .has_downloaded_files(&source_id, &remote_id)
        .map_err(|e| e.to_string())
}

pub fn run_auto_delete_now() -> Result<u32, String> {
    let rt = runtime()?;
    let all = settings::get_all_settings(&rt.db_path).map_err(|e| e.to_string())?;
    let days = all
        .get("dl_auto_delete_days")
        .and_then(|v| v.parse::<u32>().ok())
        .unwrap_or(7);
    run_auto_delete(&rt.db_path, days, &SystemClock).map_err(|e| e.to_string())
}

// --- Settings & Cover Cache ---

pub fn get_all_settings() -> Result<HashMap<String, String>, String> {
    let rt = runtime()?;
    settings::get_all_settings(&rt.db_path).map_err(|e| e.to_string())
}

pub fn set_setting(key: String, value: String) -> Result<(), String> {
    let rt = runtime()?;
    settings::set_setting(&rt.db_path, &key, &value).map_err(|e| e.to_string())?;
    if key == "dl_dir" {
        let dir = if value.trim().is_empty() {
            default_download_dir(&rt.app_dir)
        } else {
            PathBuf::from(value.trim())
        };
        rt.downloads.set_download_dir(dir);
    } else if key == "dns_provider" || key == "dns_custom_url" {
        let all = settings::get_all_settings(&rt.db_path).unwrap_or_default();
        let cfg = lumen_net::doh::DnsConfig::from_setting(
            all.get("dns_provider")
                .map(String::as_str)
                .unwrap_or("system"),
            all.get("dns_custom_url").map(String::as_str),
        );
        rt.extensions.net().set_dns_config(cfg);
    } else if key == "hub_enabled" {
        if value == "true" {
            if let Ok(mut guard) = rt.hub_server.write() {
                if guard.is_none() {
                    *guard = hub::maybe_start_desktop_hub(
                        &rt.app_dir,
                        &rt.db_path,
                        rt.downloads.clone(),
                        Arc::clone(&rt.clock),
                    );
                }
            }
        } else {
            if let Ok(mut guard) = rt.hub_server.write() {
                *guard = None;
            }
            if let Ok(mut guard) = rt.hub_client.write() {
                *guard = None;
            }
        }
    } else if let Some(ext_id) = key.strip_prefix("ext_ua:") {
        rt.extensions
            .net()
            .set_extension_user_agent(ext_id, Some(&value));
    } else if let Some(ext_id) = key.strip_prefix("ext_wv_verified:") {
        rt.extensions
            .net()
            .set_extension_webview_verified(ext_id, value == "true");
    }
    Ok(())
}

pub fn cache_cover_image(url: String) -> Result<String, String> {
    let rt = runtime()?;
    settings::cache_cover_image(&rt.app_dir, rt.extensions.net(), &url)
        .map(|p| p.to_string_lossy().to_string())
        .map_err(|e| e.to_string())
}

pub fn test_dns_connection() -> Result<String, String> {
    let rt = runtime()?;
    let (ip, ms) = rt.extensions.net().test_dns_connection("example.com")?;
    Ok(format!("Aktif · {ip} · {ms} ms"))
}

pub fn get_active_doh_proxy_url() -> Result<Option<String>, String> {
    let rt = runtime()?;
    Ok(rt.extensions.net().playback_http_proxy())
}

pub fn register_android_webview_fetcher(port: u16, token: String) -> Result<(), String> {
    lumen_net::register_loopback_webview_fetcher(port, token)
}

// --- PC Hub & Sync (F6) ---

pub fn hub_overview() -> Result<HubOverviewDto, String> {
    let rt = runtime()?;
    let waiting_pc_count = rt
        .downloads
        .list_waiting_pc()
        .map(|v| v.len() as u32)
        .unwrap_or(0);
    let (s_run, s_host, s_port, s_name, s_sha, s_peers) =
        match rt.hub_server.read().ok().and_then(|g| {
            g.as_ref()
                .map(|srv| (srv.host.clone(), srv.port, srv.status()))
        }) {
            Some((host, port, st)) => (
                true,
                Some(host),
                Some(u32::from(port)),
                Some(st.pc_name),
                Some(st.cert_sha256),
                st.peer_count as u32,
            ),
            None => (false, None, None, None, None, 0),
        };
    let active_client = rt
        .hub_client
        .read()
        .ok()
        .and_then(|g| g.as_ref().map(|s| s.client.clone()));
    let (p_conn, p_name, p_host, p_port, p_sha, p_reach) = match active_client {
        Some(cli) => {
            let c = cli.credentials().clone();
            let reachable = cli.status().is_ok();
            (
                true,
                Some(c.pc_name),
                Some(c.host),
                Some(u32::from(c.port)),
                Some(c.cert_sha256),
                reachable,
            )
        }
        None => {
            let s = settings::get_all_settings(&rt.db_path).unwrap_or_default();
            let host = s
                .get("hub_paired_host")
                .filter(|v| !v.trim().is_empty())
                .cloned();
            let port = s.get("hub_paired_port").and_then(|v| v.parse::<u32>().ok());
            let sha = s
                .get("hub_paired_cert_sha256")
                .filter(|v| !v.trim().is_empty())
                .cloned();
            let name = s
                .get("hub_paired_pc_name")
                .filter(|v| !v.trim().is_empty())
                .cloned();
            (false, name, host, port, sha, false)
        }
    };
    Ok(HubOverviewDto {
        device_id: rt.device_id.clone(),
        server_running: s_run,
        server_host: s_host,
        server_port: s_port,
        server_pc_name: s_name,
        server_cert_sha256: s_sha,
        server_peer_count: s_peers,
        paired_connected: p_conn,
        paired_pc_name: p_name,
        paired_host: p_host,
        paired_port: p_port,
        paired_cert_sha256: p_sha,
        paired_reachable: p_reach,
        waiting_pc_count,
    })
}

pub fn hub_pairing_qr() -> Result<PairingQrDto, String> {
    let rt = runtime()?;
    let guard = rt
        .hub_server
        .read()
        .map_err(|_| "gagal membaca state PC Hub".to_string())?;
    let srv = guard
        .as_ref()
        .ok_or_else(|| "PC Hub tidak berjalan di perangkat ini".to_string())?;
    let qr = srv.generate_pairing_qr().map_err(|e| e.to_string())?;
    let qr_json = serde_json::to_string(&qr).map_err(|e| e.to_string())?;
    Ok(PairingQrDto {
        qr_json,
        host: qr.host,
        port: u32::from(qr.port),
        cert_sha256: qr.cert_sha256,
        pairing_code: qr.pairing_code,
        pc_name: qr.pc_name,
        expires_at_ms: qr.expires_at_ms,
    })
}

pub fn hub_pair(qr_json: String, device_name: String) -> Result<PairedHubDto, String> {
    let rt = runtime()?;
    let qr: PairingQrPayload = serde_json::from_str(qr_json.trim())
        .map_err(|_| "format kode QR pairing tidak valid".to_string())?;
    let clean_name = if device_name.trim().is_empty() {
        "Perangkat Lumen".to_string()
    } else {
        device_name.trim().to_string()
    };
    let creds =
        HubClient::pair_with_qr(&qr, &rt.device_id, &clean_name).map_err(|e| e.to_string())?;
    let state = HubClientState::connect(creds.clone())?;
    let _ = state.client.flush_waiting_pc_downloads(&rt.downloads);
    hub::persist_paired_metadata(&rt.db_path, &creds);
    let mut guard = rt
        .hub_client
        .write()
        .map_err(|_| "gagal menyimpan koneksi hub".to_string())?;
    *guard = Some(state);
    Ok(creds.into())
}

pub fn hub_connect_paired(
    host: String,
    port: u32,
    cert_sha256: String,
    device_token: String,
    pc_name: String,
) -> Result<u32, String> {
    let rt = runtime()?;
    let port_u16 = u16::try_from(port).map_err(|_| "port hub tidak valid".to_string())?;
    let creds = PairedHubCredentials {
        host,
        port: port_u16,
        cert_sha256,
        device_token,
        pc_name,
    };
    let state = HubClientState::connect(creds.clone())?;
    let flushed = state
        .client
        .flush_waiting_pc_downloads(&rt.downloads)
        .unwrap_or(0) as u32;
    hub::persist_paired_metadata(&rt.db_path, &creds);
    let mut guard = rt
        .hub_client
        .write()
        .map_err(|_| "gagal menyimpan koneksi hub".to_string())?;
    *guard = Some(state);
    Ok(flushed)
}

pub fn hub_disconnect() -> Result<(), String> {
    let rt = runtime()?;
    let mut guard = rt
        .hub_client
        .write()
        .map_err(|_| "gagal memutus koneksi hub".to_string())?;
    *guard = None;
    hub::clear_paired_metadata(&rt.db_path);
    Ok(())
}

pub fn hub_peers() -> Result<Vec<PeerInfoDto>, String> {
    let rt = runtime()?;
    let guard = rt
        .hub_server
        .read()
        .map_err(|_| "gagal membaca state PC Hub".to_string())?;
    let Some(srv) = guard.as_ref() else {
        return Ok(Vec::new());
    };
    srv.list_peers()
        .map(|v| v.into_iter().map(Into::into).collect())
        .map_err(|e| e.to_string())
}

pub fn hub_forget_peer(device_id: String) -> Result<(), String> {
    let rt = runtime()?;
    let guard = rt
        .hub_server
        .read()
        .map_err(|_| "gagal membaca state PC Hub".to_string())?;
    let srv = guard
        .as_ref()
        .ok_or_else(|| "PC Hub tidak berjalan di perangkat ini".to_string())?;
    srv.forget_peer(&device_id).map_err(|e| e.to_string())
}

pub fn hub_rename_peer(device_id: String, new_name: String) -> Result<(), String> {
    let rt = runtime()?;
    let guard = rt
        .hub_server
        .read()
        .map_err(|_| "gagal membaca state PC Hub".to_string())?;
    let srv = guard
        .as_ref()
        .ok_or_else(|| "PC Hub tidak berjalan di perangkat ini".to_string())?;
    srv.rename_peer(&device_id, &new_name)
        .map_err(|e| e.to_string())
}

pub fn hub_discover_lan() -> Result<Vec<DiscoveredHubDto>, String> {
    let list = discover_hubs(std::time::Duration::from_millis(1800));
    Ok(list.into_iter().map(Into::into).collect())
}

pub fn hub_sync_now() -> Result<SyncSummaryDto, String> {
    let rt = runtime()?;
    let client = rt
        .hub_client
        .read()
        .map_err(|_| "gagal membaca koneksi hub".to_string())?
        .as_ref()
        .map(|s| s.client.clone())
        .ok_or_else(|| "belum terhubung ke PC Hub".to_string())?;

    let all = settings::get_all_settings(&rt.db_path).unwrap_or_default();
    let cursor = all
        .get("hub_last_sync_hlc")
        .filter(|s| !s.trim().is_empty())
        .map(String::as_str);

    let (summary, new_cursor) = client
        .sync_bidirectional(&rt.db_path, &rt.clock, now_ms(), cursor)
        .map_err(|e| e.to_string())?;
    if let Some(c) = new_cursor {
        let _ = settings::set_setting(&rt.db_path, "hub_last_sync_hlc", &c);
    }
    let flushed = client
        .flush_waiting_pc_downloads(&rt.downloads)
        .unwrap_or(0) as u32;
    Ok(SyncSummaryDto {
        pushed: summary.pushed as u32,
        pulled_applied: summary.pulled_applied as u32,
        pulled_stale: summary.pulled_stale as u32,
        pulled_duplicate: summary.pulled_duplicate as u32,
        flushed_downloads: flushed,
    })
}

pub fn hub_flush_waiting_downloads() -> Result<u32, String> {
    let rt = runtime()?;
    let client = rt
        .hub_client
        .read()
        .map_err(|_| "gagal membaca koneksi hub".to_string())?
        .as_ref()
        .map(|s| s.client.clone())
        .ok_or_else(|| "belum terhubung ke PC Hub".to_string())?;
    client
        .flush_waiting_pc_downloads(&rt.downloads)
        .map(|n| n as u32)
        .map_err(|e| e.to_string())
}

pub fn hub_list_remote_downloads() -> Result<Vec<DownloadItemDto>, String> {
    let rt = runtime()?;
    let client = rt
        .hub_client
        .read()
        .ok()
        .and_then(|g| g.as_ref().map(|s| s.client.clone()));
    let Some(cli) = client else {
        return Ok(Vec::new());
    };
    cli.list_downloads()
        .map(|v| {
            v.into_iter()
                .map(|item| {
                    let mut dto: DownloadItemDto = item.into();
                    dto.id = -dto.id.abs();
                    dto.location = "pc".to_string();
                    dto
                })
                .collect()
        })
        .map_err(|e| e.to_string())
}

pub fn hub_list_remote_files() -> Result<Vec<RemoteFileDto>, String> {
    let rt = runtime()?;
    let client = rt
        .hub_client
        .read()
        .ok()
        .and_then(|g| g.as_ref().map(|s| s.client.clone()));
    let Some(cli) = client else {
        return Ok(Vec::new());
    };
    cli.list_files()
        .map(|v| v.into_iter().map(Into::into).collect())
        .map_err(|e| e.to_string())
}

pub fn hub_check_app_update(abi: String) -> Result<Option<AppUpdateDto>, String> {
    let rt = runtime()?;
    let client = rt
        .hub_client
        .read()
        .ok()
        .and_then(|g| g.as_ref().map(|s| s.client.clone()));
    let Some(cli) = client else {
        return Ok(None);
    };
    let pc_name = cli.credentials().pc_name.clone();
    cli.check_app_update(abi.trim())
        .map(|opt| opt.map(|info| AppUpdateDto::from((info, pc_name))))
        .map_err(|e| e.to_string())
}

pub fn hub_download_app_update(
    abi: String,
    expected_sha256: Option<String>,
) -> Result<String, String> {
    let rt = runtime()?;
    let client = rt
        .hub_client
        .read()
        .map_err(|_| "gagal membaca koneksi hub".to_string())?
        .as_ref()
        .map(|s| s.client.clone())
        .ok_or_else(|| "belum terhubung ke PC Hub".to_string())?;
    let dest = rt
        .app_dir
        .join("cache")
        .join("updates")
        .join("lumen-update.apk");
    client
        .download_app_apk(abi.trim(), &dest, expected_sha256.as_deref())
        .map_err(|e| e.to_string())?;
    Ok(dest.to_string_lossy().to_string())
}

pub fn get_windows_autostart() -> Result<bool, String> {
    Ok(hub::get_windows_autostart())
}

pub fn set_windows_autostart(enabled: bool) -> Result<(), String> {
    hub::set_windows_autostart(enabled)
}

// --- Schedule & Notifications (F7) ---

pub fn list_library_schedule(
    kind: String,
    tz_offset_minutes: i32,
) -> Result<Vec<ScheduleEntryDto>, String> {
    let rt = runtime()?;
    lumen_schedule::list_library_schedule(
        &rt.db_path,
        parse_kind(&kind),
        &lumen_schedule::SystemClock,
        tz_offset_minutes,
    )
    .map(|v| v.into_iter().map(Into::into).collect())
    .map_err(|e| e.to_string())
}

pub fn poll_schedule_now(
    tz_offset_minutes: i32,
    force_all: bool,
) -> Result<Vec<ScheduleNotificationDto>, String> {
    let rt = runtime()?;
    let mut emitted = schedule::poll_now(
        &rt.db_path,
        &rt.extensions,
        &rt.hub_client,
        tz_offset_minutes,
        force_all,
    )?;
    let queued = rt.scheduler.drain();
    emitted.extend(queued);
    Ok(emitted.into_iter().map(Into::into).collect())
}

pub fn drain_schedule_notifications() -> Result<Vec<ScheduleNotificationDto>, String> {
    let rt = runtime()?;
    Ok(rt.scheduler.drain().into_iter().map(Into::into).collect())
}

// --- Sessions, Login & Account History (F8) ---

pub fn list_account_extensions() -> Result<Vec<AccountExtensionDto>, String> {
    let rt = runtime()?;
    let installed = rt.extensions.list_installed().map_err(|e| e.to_string())?;
    let mut out = Vec::new();
    for ext in installed {
        if !ext.enabled {
            continue;
        }
        let Ok(manifest) = rt.extensions.call_extension::<_, ExtensionManifest>(
            &ext.id,
            "manifest",
            &serde_json::json!({}),
        ) else {
            continue;
        };
        if !manifest.capabilities.login && !manifest.capabilities.account_history {
            continue;
        }
        let login_info = rt
            .extensions
            .call_extension::<_, Option<LoginInfo>>(&ext.id, "login_info", &serde_json::json!({}))
            .ok()
            .flatten();
        out.push(
            AccountExtensionInfo {
                id: ext.id.clone(),
                name: ext.name,
                supports_login: manifest.capabilities.login,
                supports_account_history: manifest.capabilities.account_history,
                supports_push_progress: manifest.capabilities.push_progress,
                session_status: rt.sessions.status(&ext.id).as_str().to_string(),
                login_info,
            }
            .into(),
        );
    }
    Ok(out)
}

pub fn ext_login_info(ext_id: String) -> Result<Option<LoginInfoDto>, String> {
    let rt = runtime()?;
    let info: Option<LoginInfo> = rt
        .extensions
        .call_extension(&ext_id, "login_info", &serde_json::json!({}))
        .map_err(|e| e.to_string())?;
    Ok(info.map(Into::into))
}

pub fn set_session(ext_id: String, domain_url: String, cookies: String) -> Result<u32, String> {
    let rt = runtime()?;
    let count = rt
        .sessions
        .set_session(rt.extensions.net(), &ext_id, &domain_url, &cookies)?;
    Ok(count as u32)
}

pub fn clear_session(ext_id: String) -> Result<(), String> {
    let rt = runtime()?;
    rt.sessions.clear_session(rt.extensions.net(), &ext_id)
}

pub fn session_status(ext_id: String) -> Result<String, String> {
    let rt = runtime()?;
    Ok(rt.sessions.status(&ext_id).as_str().to_string())
}

pub fn ext_account_history(ext_id: String, page: u32) -> Result<AccountHistoryPageDto, String> {
    let rt = runtime()?;
    let res: Result<Page<AccountHistoryItem>, CoreError> =
        rt.extensions
            .call_extension(&ext_id, "account_history", &PageInput { page: page.max(1) });
    match res {
        Ok(p) => Ok(p.into()),
        Err(err) => {
            if matches!(
                err,
                CoreError::Host(HostError::Extension(ref e))
                    if e.kind == ExtensionErrorKind::AuthRequired
            ) {
                rt.sessions.mark_expired(&ext_id);
                return Err("AUTH_REQUIRED: sesi habis, silakan login ulang".to_string());
            }
            Err(err.to_string())
        }
    }
}

pub fn ext_push_progress(
    ext_id: String,
    episode_id: String,
    position_ms: i64,
    duration_ms: i64,
) -> Result<(), String> {
    let rt = runtime()?;
    let res: Result<(), CoreError> = rt.extensions.call_extension(
        &ext_id,
        "push_progress",
        &PushProgressInput {
            episode_id,
            position_ms,
            duration_ms,
        },
    );
    if let Err(err) = res {
        if matches!(
            err,
            CoreError::Host(HostError::Extension(ref e))
                if e.kind == ExtensionErrorKind::AuthRequired
        ) {
            rt.sessions.mark_expired(&ext_id);
        }
        return Err(err.to_string());
    }
    Ok(())
}

pub fn desktop_secure_write(key: String, value: String) -> Result<(), String> {
    let rt = runtime()?;
    session::desktop_secure_write(&rt.app_dir, &key, &value)
}

pub fn desktop_secure_read(key: String) -> Result<Option<String>, String> {
    let rt = runtime()?;
    session::desktop_secure_read(&rt.app_dir, &key)
}

pub fn desktop_secure_delete(key: String) -> Result<(), String> {
    let rt = runtime()?;
    session::desktop_secure_delete(&rt.app_dir, &key)
}

// --- Backup, Restore & Storage Info (F9) ---

pub fn get_effective_download_dir() -> Result<String, String> {
    let rt = runtime()?;
    let all = settings::get_all_settings(&rt.db_path).unwrap_or_default();
    let dir = all
        .get("dl_dir")
        .filter(|s| !s.trim().is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| default_download_dir(&rt.app_dir));
    Ok(dir.to_string_lossy().to_string())
}

pub fn change_download_dir(new_dir: String) -> Result<RelocateDownloadsDto, String> {
    let rt = runtime()?;
    let trimmed = new_dir.trim();
    let target_dir = if trimmed.is_empty() {
        default_download_dir(&rt.app_dir)
    } else {
        PathBuf::from(trimmed)
    };
    let summary = rt
        .downloads
        .relocate_downloads(target_dir)
        .map_err(|e| e.to_string())?;
    settings::set_setting(&rt.db_path, "dl_dir", trimmed).map_err(|e| e.to_string())?;
    Ok(summary.into())
}

pub fn get_default_backup_path() -> Result<String, String> {
    let rt = runtime()?;
    let all = settings::get_all_settings(&rt.db_path).unwrap_or_default();
    let dir = all
        .get("backup_dir")
        .filter(|s| !s.trim().is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| rt.app_dir.join("backups"));
    let _ = std::fs::create_dir_all(&dir);
    Ok(dir.join("lumen-backup.json").to_string_lossy().to_string())
}

pub fn export_backup_to_file(output_path: String) -> Result<String, String> {
    let rt = runtime()?;
    backup::export_backup_to_file(&rt.db_path, std::path::Path::new(output_path.trim()))
}

pub fn import_backup_from_file(input_path: String) -> Result<RestoreSummaryDto, String> {
    let rt = runtime()?;
    backup::import_backup_from_file(&rt.db_path, std::path::Path::new(input_path.trim()))
        .map(Into::into)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn returns_core_version() {
        assert!(core_version().starts_with("Lumen Core v"));
        assert!(db_schema_version() >= 1);
    }
}
