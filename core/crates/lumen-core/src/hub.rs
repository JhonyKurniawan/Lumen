use std::path::Path;
use std::sync::{Arc, RwLock};

use lumen_db::Database;
use lumen_download::DownloadManager;
use lumen_hub::{HubClient, HubServer, HubStreamRelay, PairedHubCredentials, RemoteFileInfo};
use lumen_model::{Episode, MediaRef, StreamKind, VideoSource};
use lumen_sync::{
    record_change, CategoryPayload, HistoryPayload, HlcClock, LibraryEntryPayload, ProgressPayload,
    SkipMarkPayload,
};
use rand::RngCore;
use rusqlite::OptionalExtension;

use crate::library::{now_ms, parse_kind};
use crate::settings;

pub const DEFAULT_HUB_PORT: u16 = 41777;
const HISTORY_BUCKET_MS: i64 = 30 * 60 * 1000;

pub struct HubClientState {
    pub client: HubClient,
    pub relay: HubStreamRelay,
}

impl HubClientState {
    pub fn connect(creds: PairedHubCredentials) -> Result<Self, String> {
        let client = HubClient::from_credentials(creds).map_err(|e| e.to_string())?;
        let relay = HubStreamRelay::start(client.clone()).map_err(|e| e.to_string())?;
        Ok(Self { client, relay })
    }
}

pub fn ensure_device_id(db_path: &Path) -> String {
    let all = settings::get_all_settings(db_path).unwrap_or_default();
    if let Some(id) = all.get("device_id").filter(|s| !s.trim().is_empty()) {
        return id.clone();
    }
    let mut bytes = [0u8; 8];
    rand::thread_rng().fill_bytes(&mut bytes);
    let prefix = if cfg!(target_os = "android") {
        "hp"
    } else {
        "pc"
    };
    let id = format!("{prefix}-{}", hex::encode(bytes));
    let _ = settings::set_setting(db_path, "device_id", &id);
    id
}

pub fn default_pc_name(db_path: &Path) -> String {
    let all = settings::get_all_settings(db_path).unwrap_or_default();
    if let Some(name) = all.get("hub_pc_name").filter(|s| !s.trim().is_empty()) {
        return name.clone();
    }
    std::env::var("COMPUTERNAME")
        .or_else(|_| std::env::var("HOSTNAME"))
        .ok()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| "Lumen PC".to_string())
}

pub fn has_any_paired_peer(db_path: &Path) -> bool {
    let Ok(db) = Database::open(db_path) else {
        return false;
    };
    db.connection()
        .query_row("SELECT COUNT(*) FROM peer", [], |r| r.get::<_, i64>(0))
        .map(|n| n > 0)
        .unwrap_or(false)
}

/// Returns whether PC Hub & sync is enabled.
/// Honors explicit `hub_enabled` (`"true"` / `"false"`). When unset on upgrades
/// from older versions, stays enabled only if a paired host or peer already
/// exists; fresh installs start OFF.
pub fn is_hub_enabled(db_path: &Path) -> bool {
    let all = settings::get_all_settings(db_path).unwrap_or_default();
    if let Some(val) = all.get("hub_enabled") {
        return val == "true";
    }
    if all
        .get("hub_paired_host")
        .is_some_and(|s| !s.trim().is_empty())
    {
        return true;
    }
    has_any_paired_peer(db_path)
}

pub fn maybe_start_desktop_hub(
    app_dir: &Path,
    db_path: &Path,
    downloads: DownloadManager,
    clock: Arc<HlcClock>,
) -> Option<HubServer> {
    if cfg!(target_os = "android") {
        return None;
    }
    if std::env::var("LUMEN_DISABLE_HUB").ok().as_deref() == Some("1") {
        return None;
    }
    if !is_hub_enabled(db_path) {
        return None;
    }
    let all = settings::get_all_settings(db_path).unwrap_or_default();
    let preferred_port = std::env::var("LUMEN_HUB_PORT")
        .ok()
        .and_then(|v| v.parse::<u16>().ok())
        .or_else(|| all.get("hub_port").and_then(|v| v.parse::<u16>().ok()))
        .unwrap_or(DEFAULT_HUB_PORT);
    let enable_mdns = std::env::var("LUMEN_DISABLE_MDNS").ok().as_deref() != Some("1");
    let pc_name = default_pc_name(db_path);
    let hub_dir = app_dir.join("hub");

    HubServer::start(
        &format!("0.0.0.0:{preferred_port}"),
        &hub_dir,
        db_path.to_path_buf(),
        pc_name.clone(),
        downloads.clone(),
        Arc::clone(&clock),
        enable_mdns,
    )
    .or_else(|_| {
        HubServer::start(
            "0.0.0.0:0",
            &hub_dir,
            db_path.to_path_buf(),
            pc_name,
            downloads,
            clock,
            enable_mdns,
        )
    })
    .ok()
}

pub fn persist_paired_metadata(db_path: &Path, creds: &PairedHubCredentials) {
    let _ = settings::set_setting(db_path, "hub_enabled", "true");
    let _ = settings::set_setting(db_path, "hub_paired_host", &creds.host);
    let _ = settings::set_setting(db_path, "hub_paired_port", &creds.port.to_string());
    let _ = settings::set_setting(db_path, "hub_paired_cert_sha256", &creds.cert_sha256);
    let _ = settings::set_setting(db_path, "hub_paired_pc_name", &creds.pc_name);
}

pub fn clear_paired_metadata(db_path: &Path) {
    for k in [
        "hub_paired_host",
        "hub_paired_port",
        "hub_paired_cert_sha256",
        "hub_paired_pc_name",
        "hub_last_sync_hlc",
        "hub_ext_pubkey",
    ] {
        let _ = settings::set_setting(db_path, k, "");
    }
}

pub fn resolve_hub_source(
    slot: &RwLock<Option<HubClientState>>,
    media: &MediaRef,
    episode: &Episode,
) -> Option<VideoSource> {
    let (client, pc_name, relay_url) = {
        let guard = slot.read().ok()?;
        let st = guard.as_ref()?;
        let files: Vec<RemoteFileInfo> = st.client.list_files().ok()?;
        let matched = files.into_iter().find(|f| {
            f.source_id == media.source_id && f.media_id == media.id && f.episode_id == episode.id
        })?;
        let url = st.relay.url_for(matched.download_id, &matched.entry_file);
        let name = st.client.credentials().pc_name.clone();
        (matched, name, url)
    };
    Some(VideoSource {
        url: relay_url,
        kind: if client.is_hls {
            StreamKind::Hls
        } else {
            StreamKind::Mp4
        },
        quality: client.quality,
        server: format!("PC Hub ({pc_name})"),
        headers: Vec::new(),
        subtitles: Vec::new(),
    })
}

pub fn record_category_change(
    db_path: &Path,
    clock: &HlcClock,
    kind: &str,
    name: &str,
    sort_order: i64,
    deleted: bool,
) {
    let payload = CategoryPayload {
        kind: kind.to_string(),
        name: name.to_string(),
        sort_order,
        deleted,
    };
    let key = format!("{kind}:{name}");
    let _ = record_change(db_path, "category", &key, &payload, clock, now_ms());
}

pub fn lookup_category_meta(db_path: &Path, category_id: i64) -> Option<(String, String, i64)> {
    let db = Database::open(db_path).ok()?;
    db.connection()
        .query_row(
            "SELECT kind, name, sort_order FROM category WHERE id = ?1",
            [category_id],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )
        .optional()
        .ok()
        .flatten()
}

pub fn record_library_entry_change(
    db_path: &Path,
    clock: &HlcClock,
    source_id: &str,
    remote_id: &str,
    deleted: bool,
) {
    let Ok(db) = Database::open(db_path) else {
        return;
    };
    let media_row: Option<(i64, String, String, Option<String>, String)> = db
        .connection()
        .query_row(
            "SELECT id, kind, title, cover_url, url FROM media WHERE source_id = ?1 AND remote_id = ?2",
            rusqlite::params![source_id, remote_id],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?)),
        )
        .optional()
        .ok()
        .flatten();
    let Some((mid, kind_s, title, cover_url, url)) = media_row else {
        return;
    };
    let (added_at, last_watched_at) = db
        .connection()
        .query_row(
            "SELECT added_at, last_watched_at FROM library_entry WHERE media_id = ?1",
            [mid],
            |r| Ok((r.get::<_, i64>(0)?, r.get::<_, Option<i64>>(1)?)),
        )
        .optional()
        .ok()
        .flatten()
        .unwrap_or((now_ms(), None));
    let category_names = if deleted {
        Vec::new()
    } else {
        db.connection()
            .prepare(
                "SELECT c.name FROM category c
                 INNER JOIN library_category lc ON lc.category_id = c.id
                 WHERE lc.media_id = ?1 ORDER BY c.sort_order ASC, c.name ASC",
            )
            .ok()
            .and_then(|mut stmt| {
                stmt.query_map([mid], |r| r.get::<_, String>(0))
                    .ok()
                    .map(|rows| rows.filter_map(Result::ok).collect())
            })
            .unwrap_or_default()
    };
    let payload = LibraryEntryPayload {
        media: MediaRef {
            source_id: source_id.to_string(),
            id: remote_id.to_string(),
            kind: parse_kind(&kind_s),
            title,
            cover_url,
            url,
            duration: None,
        },
        added_at,
        last_watched_at,
        category_names,
        deleted,
    };
    let key = format!("{source_id}:{remote_id}");
    let _ = record_change(db_path, "library_entry", &key, &payload, clock, now_ms());
}

pub fn record_progress_sync(
    db_path: &Path,
    clock: &HlcClock,
    media: &MediaRef,
    episode: &Episode,
    position_ms: i64,
    duration_ms: i64,
) {
    let ts = now_ms();
    let pos = position_ms.max(0);
    let dur = duration_ms.max(0);
    let completed = crate::settings::is_completed_for_kind(db_path, media.kind, pos, dur);
    let prog = ProgressPayload {
        media: media.clone(),
        episode: episode.clone(),
        position_ms: pos,
        duration_ms: dur,
        completed,
        updated_at: ts,
    };
    let p_key = format!("{}:{}:{}", media.source_id, media.id, episode.id);
    let _ = record_change(db_path, "progress", &p_key, &prog, clock, ts);

    let bucket = ts / HISTORY_BUCKET_MS;
    let h_key = format!(
        "{}:{}:{}:{}:{bucket}",
        clock.device_id(),
        media.source_id,
        media.id,
        episode.id
    );
    let already_logged = Database::open(db_path)
        .ok()
        .and_then(|db| {
            db.connection()
                .query_row(
                    "SELECT 1 FROM change_log WHERE entity = 'history' AND entity_key = ?1 LIMIT 1",
                    [&h_key],
                    |r| r.get::<_, i64>(0),
                )
                .optional()
                .ok()
                .flatten()
        })
        .is_some();
    if !already_logged {
        let hist = HistoryPayload {
            media: media.clone(),
            episode: episode.clone(),
            position_ms: pos,
            watched_at: ts,
            device_id: clock.device_id().to_string(),
        };
        let _ = record_change(db_path, "history", &h_key, &hist, clock, ts);
    }
}

pub fn record_skip_mark_sync(db_path: &Path, clock: &HlcClock, source_id: &str, remote_id: &str) {
    let Ok(Some(mark)) = crate::playback::get_skip_mark(db_path, source_id, remote_id) else {
        return;
    };
    let ts = now_ms();
    let payload = SkipMarkPayload {
        source_id: source_id.to_string(),
        remote_id: remote_id.to_string(),
        intro_start_ms: mark.intro_start_ms,
        intro_end_ms: mark.intro_end_ms,
        outro_start_ms: mark.outro_start_ms,
        updated_at: ts,
    };
    let key = format!("{source_id}:{remote_id}");
    let _ = record_change(db_path, "skip_mark", &key, &payload, clock, ts);
}

#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

#[cfg(target_os = "windows")]
pub fn get_windows_autostart() -> bool {
    use std::os::windows::process::CommandExt;
    use std::process::Command;
    Command::new("reg")
        .creation_flags(CREATE_NO_WINDOW)
        .args([
            "query",
            r"HKCU\Software\Microsoft\Windows\CurrentVersion\Run",
            "/v",
            "Lumen",
        ])
        .output()
        .map(|o| o.status.success())
        .unwrap_or(false)
}

#[cfg(not(target_os = "windows"))]
pub fn get_windows_autostart() -> bool {
    false
}

#[cfg(target_os = "windows")]
pub fn set_windows_autostart(enabled: bool) -> Result<(), String> {
    use std::os::windows::process::CommandExt;
    use std::process::Command;
    if enabled {
        let exe = std::env::current_exe().map_err(|e| e.to_string())?;
        let quoted = format!("\"{}\"", exe.to_string_lossy());
        let out = Command::new("reg")
            .creation_flags(CREATE_NO_WINDOW)
            .args([
                "add",
                r"HKCU\Software\Microsoft\Windows\CurrentVersion\Run",
                "/v",
                "Lumen",
                "/t",
                "REG_SZ",
                "/d",
                &quoted,
                "/f",
            ])
            .output()
            .map_err(|e| e.to_string())?;
        if !out.status.success() {
            return Err(String::from_utf8_lossy(&out.stderr).trim().to_string());
        }
    } else {
        let out = Command::new("reg")
            .creation_flags(CREATE_NO_WINDOW)
            .args([
                "delete",
                r"HKCU\Software\Microsoft\Windows\CurrentVersion\Run",
                "/v",
                "Lumen",
                "/f",
            ])
            .output()
            .map_err(|e| e.to_string())?;
        // Missing value is already disabled.
        if !out.status.success() && get_windows_autostart() {
            return Err(String::from_utf8_lossy(&out.stderr).trim().to_string());
        }
    }
    Ok(())
}

#[cfg(not(target_os = "windows"))]
pub fn set_windows_autostart(_enabled: bool) -> Result<(), String> {
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hub_enabled_defaults_off_and_honors_explicit_or_paired_state() {
        let dir = tempfile::tempdir().expect("tempdir");
        let db_path = dir.path().join("lumen.db");
        let _db = Database::open(&db_path).expect("db");

        // Fresh install starts cleanly OFF.
        assert!(!is_hub_enabled(&db_path));

        // Legacy paired host (without explicit hub_enabled) stays ON seamlessly.
        settings::set_setting(&db_path, "hub_paired_host", "192.168.1.10").expect("host");
        assert!(is_hub_enabled(&db_path));

        // Explicit "false" overrides paired host.
        settings::set_setting(&db_path, "hub_enabled", "false").expect("off");
        assert!(!is_hub_enabled(&db_path));

        // Explicit "true" turns Hub ON.
        settings::set_setting(&db_path, "hub_enabled", "true").expect("on");
        assert!(is_hub_enabled(&db_path));
    }
}
