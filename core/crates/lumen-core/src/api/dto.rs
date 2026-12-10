use std::collections::HashMap;

use lumen_download::{DownloadItem, RelocateSummary};
use lumen_hub::{AppUpdateInfo, DiscoveredHub, PairedHubCredentials, PeerInfo, RemoteFileInfo};
use lumen_model::{
    AccountHistoryItem, Episode, ExtensionHealthStatus, FilterDef, FilterKind, FilterOption,
    HomeSection, LoginInfo, MediaDetails, MediaKind, MediaRef, Page, RepoExtensionEntry,
    ScheduleDay, StreamKind, Subtitle, VideoSource,
};
use lumen_schedule::{ScheduleEntry, ScheduleNotification};

use crate::backup::RestoreSummary;
use crate::duplicate::LibraryDuplicateMatch;
use crate::extensions::{InstalledExtension, RepoRecord};
use crate::library::{
    CachedMediaBundle, CategoryRecord, ContinueWatchingItem, EpisodeProgress, HistoryEntry,
    LibraryItem, LibraryView,
};
use crate::playback::{PlaybackResolution, SkipMark};
use crate::session::AccountExtensionInfo;

pub struct RepoDto {
    pub url: String,
    pub name: String,
    pub public_key: String,
}

impl From<RepoRecord> for RepoDto {
    fn from(r: RepoRecord) -> Self {
        Self {
            url: r.url,
            name: r.name,
            public_key: r.public_key,
        }
    }
}

pub struct AvailableExtensionDto {
    pub repo_url: String,
    pub id: String,
    pub name: String,
    pub version: String,
    pub abi_version: u32,
    pub kinds: Vec<String>,
    pub icon_url: Option<String>,
    pub sha256: String,
}

impl From<(String, RepoExtensionEntry)> for AvailableExtensionDto {
    fn from((repo_url, e): (String, RepoExtensionEntry)) -> Self {
        Self {
            repo_url,
            id: e.id,
            name: e.name,
            version: e.version,
            abi_version: e.abi_version,
            kinds: e
                .kinds
                .into_iter()
                .map(|k| k.as_str().to_string())
                .collect(),
            icon_url: e.icon_url,
            sha256: e.sha256,
        }
    }
}

pub struct InstalledExtensionDto {
    pub id: String,
    pub name: String,
    pub version: String,
    pub kinds: Vec<String>,
    pub abi_version: u32,
    pub enabled: bool,
    pub repo_url: Option<String>,
    pub sha256: Option<String>,
    pub icon_url: Option<String>,
    pub settings: HashMap<String, String>,
    pub health: String,
}

impl From<InstalledExtension> for InstalledExtensionDto {
    fn from(e: InstalledExtension) -> Self {
        let health = match e.health {
            ExtensionHealthStatus::Healthy => "healthy",
            ExtensionHealthStatus::Degraded => "degraded",
            ExtensionHealthStatus::NeedsAppUpdate => "needs_app_update",
        };
        Self {
            id: e.id,
            name: e.name,
            version: e.version,
            kinds: e
                .kinds
                .into_iter()
                .map(|k| k.as_str().to_string())
                .collect(),
            abi_version: e.abi_version,
            enabled: e.enabled,
            repo_url: e.repo_url,
            sha256: Some(e.sha256),
            icon_url: e.icon_url,
            settings: e.settings,
            health: health.to_string(),
        }
    }
}

pub struct FilterOptionDto {
    pub value: String,
    pub label: String,
}

impl From<FilterOption> for FilterOptionDto {
    fn from(o: FilterOption) -> Self {
        Self {
            value: o.value,
            label: o.label,
        }
    }
}

pub struct FilterDefDto {
    pub key: String,
    pub label: String,
    pub kind: String,
    pub options: Vec<FilterOptionDto>,
    pub default_value: String,
    pub placeholder: Option<String>,
}

impl From<FilterDef> for FilterDefDto {
    fn from(f: FilterDef) -> Self {
        let kind = match f.kind {
            FilterKind::Select => "select",
            FilterKind::MultiSelect => "multi_select",
            FilterKind::Toggle => "toggle",
            FilterKind::Text => "text",
        };
        Self {
            key: f.key,
            label: f.label,
            kind: kind.to_string(),
            options: f.options.into_iter().map(Into::into).collect(),
            default_value: f.default_value,
            placeholder: f.placeholder,
        }
    }
}

pub struct MediaRefDto {
    pub source_id: String,
    pub id: String,
    pub kind: String,
    pub title: String,
    pub cover_url: Option<String>,
    pub url: String,
    pub duration: Option<String>,
}

impl From<MediaRef> for MediaRefDto {
    fn from(m: MediaRef) -> Self {
        Self {
            source_id: m.source_id,
            id: m.id,
            kind: m.kind.as_str().to_string(),
            title: m.title,
            cover_url: m.cover_url,
            url: m.url,
            duration: m.duration,
        }
    }
}

impl MediaRefDto {
    pub(crate) fn into_model(self) -> MediaRef {
        let kind = match self.kind.as_str() {
            "film" => MediaKind::Film,
            "video" => MediaKind::Video,
            _ => MediaKind::Anime,
        };
        MediaRef {
            source_id: self.source_id,
            id: self.id,
            kind,
            title: self.title,
            cover_url: self.cover_url,
            url: self.url,
            duration: self.duration,
        }
    }
}

pub struct MediaDetailsDto {
    pub reference: MediaRefDto,
    pub synopsis: Option<String>,
    pub genres: Vec<String>,
    pub status: Option<String>,
    pub year: Option<u32>,
    pub rating: Option<f32>,
    pub duration: Option<String>,
    pub uploader: Option<String>,
}

impl From<MediaDetails> for MediaDetailsDto {
    fn from(d: MediaDetails) -> Self {
        Self {
            reference: d.reference.into(),
            synopsis: d.synopsis,
            genres: d.genres,
            status: d.status,
            year: d.year.map(u32::from),
            rating: d.rating,
            duration: d.duration,
            uploader: d.uploader,
        }
    }
}

pub struct EpisodeDto {
    pub id: String,
    pub number: f32,
    pub title: Option<String>,
    pub released_at: Option<i64>,
}

impl From<Episode> for EpisodeDto {
    fn from(e: Episode) -> Self {
        Self {
            id: e.id,
            number: e.number,
            title: e.title,
            released_at: e.released_at,
        }
    }
}

impl EpisodeDto {
    pub(crate) fn into_model(self) -> Episode {
        Episode {
            id: self.id,
            number: self.number,
            title: self.title,
            released_at: self.released_at,
        }
    }
}

pub struct SubtitleDto {
    pub url: String,
    pub lang: String,
    pub label: String,
    pub format: String,
}

impl From<Subtitle> for SubtitleDto {
    fn from(s: Subtitle) -> Self {
        Self {
            url: s.url,
            lang: s.lang,
            label: s.label,
            format: s.format,
        }
    }
}

pub struct VideoSourceDto {
    pub url: String,
    pub kind: String,
    pub quality: Option<String>,
    pub server: String,
    pub headers: HashMap<String, String>,
    pub subtitles: Vec<SubtitleDto>,
}

impl From<VideoSource> for VideoSourceDto {
    fn from(v: VideoSource) -> Self {
        let kind = match v.kind {
            StreamKind::Hls => "hls",
            StreamKind::Mp4 => "mp4",
        };
        Self {
            url: v.url,
            kind: kind.to_string(),
            quality: v.quality,
            server: v.server,
            headers: v.headers.into_iter().collect(),
            subtitles: v.subtitles.into_iter().map(Into::into).collect(),
        }
    }
}

pub struct SkipMarkDto {
    pub intro_start_ms: Option<i64>,
    pub intro_end_ms: Option<i64>,
    pub outro_start_ms: Option<i64>,
}

impl From<SkipMark> for SkipMarkDto {
    fn from(s: SkipMark) -> Self {
        Self {
            intro_start_ms: s.intro_start_ms,
            intro_end_ms: s.intro_end_ms,
            outro_start_ms: s.outro_start_ms,
        }
    }
}

pub struct PlaybackResolutionDto {
    pub origin: String,
    pub sources: Vec<VideoSourceDto>,
    pub resume_position_ms: i64,
    pub duration_ms: i64,
    pub skip_mark: Option<SkipMarkDto>,
    pub http_proxy: Option<String>,
}

impl From<PlaybackResolution> for PlaybackResolutionDto {
    fn from(r: PlaybackResolution) -> Self {
        Self {
            origin: r.origin,
            sources: r.sources.into_iter().map(Into::into).collect(),
            resume_position_ms: r.resume_position_ms,
            duration_ms: r.duration_ms,
            skip_mark: r.skip_mark.map(Into::into),
            http_proxy: r.http_proxy,
        }
    }
}

pub struct HomeSectionDto {
    pub title: String,
    pub items: Vec<MediaRefDto>,
}

impl From<HomeSection> for HomeSectionDto {
    fn from(s: HomeSection) -> Self {
        Self {
            title: s.title,
            items: s.items.into_iter().map(Into::into).collect(),
        }
    }
}

pub struct MediaPageDto {
    pub items: Vec<MediaRefDto>,
    pub has_next: bool,
}

impl From<Page<MediaRef>> for MediaPageDto {
    fn from(p: Page<MediaRef>) -> Self {
        Self {
            items: p.items.into_iter().map(Into::into).collect(),
            has_next: p.has_next,
        }
    }
}

pub struct GlobalSearchGroupDto {
    pub source_id: String,
    pub source_name: String,
    pub items: Vec<MediaRefDto>,
    pub has_next: Option<bool>,
    pub error: Option<String>,
}

pub struct ScheduleDayDto {
    pub weekday: String,
    pub items: Vec<MediaRefDto>,
}

impl From<ScheduleDay> for ScheduleDayDto {
    fn from(d: ScheduleDay) -> Self {
        Self {
            weekday: d.weekday,
            items: d.items.into_iter().map(Into::into).collect(),
        }
    }
}

pub struct CategoryDto {
    pub id: i64,
    pub kind: String,
    pub name: String,
    pub sort_order: i64,
}

impl From<CategoryRecord> for CategoryDto {
    fn from(c: CategoryRecord) -> Self {
        Self {
            id: c.id,
            kind: c.kind.as_str().to_string(),
            name: c.name,
            sort_order: c.sort_order,
        }
    }
}

pub struct LibraryItemDto {
    pub media_id: i64,
    pub media: MediaRefDto,
    pub added_at: i64,
    pub last_watched_at: Option<i64>,
    pub category_ids: Vec<i64>,
    pub downloaded_count: u32,
    pub progress_percent: Option<u32>,
    pub last_episode_number: Option<f32>,
}

impl From<LibraryItem> for LibraryItemDto {
    fn from(i: LibraryItem) -> Self {
        Self {
            media_id: i.media_id,
            media: i.media.into(),
            added_at: i.added_at,
            last_watched_at: i.last_watched_at,
            category_ids: i.category_ids,
            downloaded_count: i.downloaded_count,
            progress_percent: i.progress_percent.map(u32::from),
            last_episode_number: i.last_episode_number,
        }
    }
}

pub struct LibraryViewDto {
    pub items: Vec<LibraryItemDto>,
    pub categories: Vec<CategoryDto>,
    pub has_virtual_favorites: bool,
}

impl From<LibraryView> for LibraryViewDto {
    fn from(v: LibraryView) -> Self {
        Self {
            items: v.items.into_iter().map(Into::into).collect(),
            categories: v.categories.into_iter().map(Into::into).collect(),
            has_virtual_favorites: v.has_virtual_favorites,
        }
    }
}

pub struct ContinueWatchingDto {
    pub media: MediaRefDto,
    pub episode_id: String,
    pub episode_number: f32,
    pub position_ms: i64,
    pub duration_ms: i64,
    pub progress_percent: u32,
    pub updated_at: i64,
}

impl From<ContinueWatchingItem> for ContinueWatchingDto {
    fn from(c: ContinueWatchingItem) -> Self {
        Self {
            media: c.media.into(),
            episode_id: c.episode_id,
            episode_number: c.episode_number,
            position_ms: c.position_ms,
            duration_ms: c.duration_ms,
            progress_percent: u32::from(c.progress_percent),
            updated_at: c.updated_at,
        }
    }
}

pub struct EpisodeProgressDto {
    pub episode_id: String,
    pub position_ms: i64,
    pub duration_ms: i64,
    pub progress_percent: u32,
    pub completed: bool,
}

impl From<EpisodeProgress> for EpisodeProgressDto {
    fn from(p: EpisodeProgress) -> Self {
        Self {
            episode_id: p.episode_id,
            position_ms: p.position_ms,
            duration_ms: p.duration_ms,
            progress_percent: u32::from(p.progress_percent),
            completed: p.completed,
        }
    }
}

pub struct HistoryEntryDto {
    pub id: i64,
    pub media: MediaRefDto,
    pub episode_remote_id: String,
    pub episode_number: f32,
    pub episode_title: Option<String>,
    pub position_ms: i64,
    pub watched_at: i64,
}

impl From<HistoryEntry> for HistoryEntryDto {
    fn from(h: HistoryEntry) -> Self {
        Self {
            id: h.id,
            media: h.media.into(),
            episode_remote_id: h.episode_remote_id,
            episode_number: h.episode_number,
            episode_title: h.episode_title,
            position_ms: h.position_ms,
            watched_at: h.watched_at,
        }
    }
}

pub struct DownloadItemDto {
    pub id: i64,
    pub media: MediaRefDto,
    pub episode_id: String,
    pub episode_number: f32,
    pub episode_title: Option<String>,
    pub location: String,
    pub state: String,
    pub quality: Option<String>,
    pub server: Option<String>,
    pub path: Option<String>,
    pub bytes_done: i64,
    pub bytes_total: Option<i64>,
    pub error: Option<String>,
    pub created_at: i64,
    pub finished_at: Option<i64>,
}

impl From<DownloadItem> for DownloadItemDto {
    fn from(d: DownloadItem) -> Self {
        Self {
            id: d.id,
            media: d.media.into(),
            episode_id: d.episode_id,
            episode_number: d.episode_number,
            episode_title: d.episode_title,
            location: d.location,
            state: d.state,
            quality: d.quality,
            server: d.server,
            path: d.path,
            bytes_done: d.bytes_done,
            bytes_total: d.bytes_total,
            error: d.error,
            created_at: d.created_at,
            finished_at: d.finished_at,
        }
    }
}

pub struct HubOverviewDto {
    pub device_id: String,
    pub server_running: bool,
    pub server_host: Option<String>,
    pub server_port: Option<u32>,
    pub server_pc_name: Option<String>,
    pub server_cert_sha256: Option<String>,
    pub server_peer_count: u32,
    pub paired_connected: bool,
    pub paired_pc_name: Option<String>,
    pub paired_host: Option<String>,
    pub paired_port: Option<u32>,
    pub paired_cert_sha256: Option<String>,
    pub paired_reachable: bool,
    pub waiting_pc_count: u32,
}

pub struct PairingQrDto {
    pub qr_json: String,
    pub host: String,
    pub port: u32,
    pub cert_sha256: String,
    pub pairing_code: String,
    pub pc_name: String,
    pub expires_at_ms: i64,
}

pub struct PairedHubDto {
    pub host: String,
    pub port: u32,
    pub cert_sha256: String,
    pub device_token: String,
    pub pc_name: String,
}

impl From<PairedHubCredentials> for PairedHubDto {
    fn from(c: PairedHubCredentials) -> Self {
        Self {
            host: c.host,
            port: u32::from(c.port),
            cert_sha256: c.cert_sha256,
            device_token: c.device_token,
            pc_name: c.pc_name,
        }
    }
}

pub struct PeerInfoDto {
    pub device_id: String,
    pub name: String,
    pub cert_fingerprint: String,
    pub last_sync_hlc: Option<String>,
}

impl From<PeerInfo> for PeerInfoDto {
    fn from(p: PeerInfo) -> Self {
        Self {
            device_id: p.device_id,
            name: p.name,
            cert_fingerprint: p.cert_fingerprint,
            last_sync_hlc: p.last_sync_hlc,
        }
    }
}

pub struct DiscoveredHubDto {
    pub pc_name: String,
    pub host: String,
    pub port: u32,
    pub cert_sha256: String,
}

impl From<DiscoveredHub> for DiscoveredHubDto {
    fn from(d: DiscoveredHub) -> Self {
        Self {
            pc_name: d.pc_name,
            host: d.host,
            port: u32::from(d.port),
            cert_sha256: d.cert_sha256,
        }
    }
}

pub struct SyncSummaryDto {
    pub pushed: u32,
    pub pulled_applied: u32,
    pub pulled_stale: u32,
    pub pulled_duplicate: u32,
    pub flushed_downloads: u32,
}

pub struct RemoteFileDto {
    pub download_id: i64,
    pub source_id: String,
    pub media_id: String,
    pub episode_id: String,
    pub episode_number: f32,
    pub entry_file: String,
    pub is_hls: bool,
    pub quality: Option<String>,
    pub server: Option<String>,
    pub size_bytes: i64,
}

impl From<RemoteFileInfo> for RemoteFileDto {
    fn from(f: RemoteFileInfo) -> Self {
        Self {
            download_id: f.download_id,
            source_id: f.source_id,
            media_id: f.media_id,
            episode_id: f.episode_id,
            episode_number: f.episode_number,
            entry_file: f.entry_file,
            is_hls: f.is_hls,
            quality: f.quality,
            server: f.server,
            size_bytes: f.size_bytes as i64,
        }
    }
}

pub struct ScheduleEntryDto {
    pub media: MediaRefDto,
    pub predicted_weekday: Option<i64>,
    pub predicted_minute: Option<i64>,
    pub confidence: f64,
    pub status: String,
    pub next_check_at: i64,
    pub last_episode_number: Option<f32>,
    pub last_detected_at: Option<i64>,
    pub expected_next_at: Option<i64>,
    pub observation_count: u32,
}

impl From<ScheduleEntry> for ScheduleEntryDto {
    fn from(e: ScheduleEntry) -> Self {
        Self {
            media: e.media.into(),
            predicted_weekday: e.predicted_weekday,
            predicted_minute: e.predicted_minute,
            confidence: e.confidence,
            status: e.status,
            next_check_at: e.next_check_at,
            last_episode_number: e.last_episode_number,
            last_detected_at: e.last_detected_at,
            expected_next_at: e.expected_next_at,
            observation_count: e.observation_count,
        }
    }
}

pub struct ScheduleNotificationDto {
    pub kind: String,
    pub source_id: String,
    pub media_id: String,
    pub title: String,
    pub episode_number: Option<f32>,
    pub episode_title: Option<String>,
    pub detected_at: i64,
}

impl From<ScheduleNotification> for ScheduleNotificationDto {
    fn from(n: ScheduleNotification) -> Self {
        Self {
            kind: n.kind,
            source_id: n.source_id,
            media_id: n.media_id,
            title: n.title,
            episode_number: n.episode_number,
            episode_title: n.episode_title,
            detected_at: n.detected_at,
        }
    }
}

pub struct LoginInfoDto {
    pub login_url: String,
    pub success_url_contains: Option<String>,
    pub session_cookie_name: Option<String>,
}

impl From<LoginInfo> for LoginInfoDto {
    fn from(l: LoginInfo) -> Self {
        Self {
            login_url: l.login_url,
            success_url_contains: l.success_url_contains,
            session_cookie_name: l.session_cookie_name,
        }
    }
}

pub struct AccountExtensionDto {
    pub id: String,
    pub name: String,
    pub supports_login: bool,
    pub supports_account_history: bool,
    pub supports_push_progress: bool,
    pub session_status: String,
    pub login_info: Option<LoginInfoDto>,
}

impl From<AccountExtensionInfo> for AccountExtensionDto {
    fn from(a: AccountExtensionInfo) -> Self {
        Self {
            id: a.id,
            name: a.name,
            supports_login: a.supports_login,
            supports_account_history: a.supports_account_history,
            supports_push_progress: a.supports_push_progress,
            session_status: a.session_status,
            login_info: a.login_info.map(Into::into),
        }
    }
}

pub struct AccountHistoryItemDto {
    pub media: MediaRefDto,
    pub episode_id: Option<String>,
    pub episode_number: Option<f32>,
    pub episode_title: Option<String>,
    pub position_ms: Option<i64>,
    pub watched_at: Option<i64>,
}

impl From<AccountHistoryItem> for AccountHistoryItemDto {
    fn from(h: AccountHistoryItem) -> Self {
        Self {
            media: h.media.into(),
            episode_id: h.episode_id,
            episode_number: h.episode_number,
            episode_title: h.episode_title,
            position_ms: h.position_ms,
            watched_at: h.watched_at,
        }
    }
}

pub struct AccountHistoryPageDto {
    pub items: Vec<AccountHistoryItemDto>,
    pub has_next: bool,
}

impl From<Page<AccountHistoryItem>> for AccountHistoryPageDto {
    fn from(p: Page<AccountHistoryItem>) -> Self {
        Self {
            items: p.items.into_iter().map(Into::into).collect(),
            has_next: p.has_next,
        }
    }
}

pub struct RestoreSummaryDto {
    pub categories: u32,
    pub library_entries: u32,
    pub progress_items: u32,
    pub history_items: u32,
    pub skip_marks: u32,
    pub repos: u32,
    pub settings: u32,
}

impl From<RestoreSummary> for RestoreSummaryDto {
    fn from(s: RestoreSummary) -> Self {
        Self {
            categories: s.categories,
            library_entries: s.library_entries,
            progress_items: s.progress_items,
            history_items: s.history_items,
            skip_marks: s.skip_marks,
            repos: s.repos,
            settings: s.settings,
        }
    }
}

pub struct RelocateDownloadsDto {
    pub moved_count: u32,
    pub failed_count: u32,
    pub skipped_active: u32,
    pub new_dir: String,
}

impl From<RelocateSummary> for RelocateDownloadsDto {
    fn from(s: RelocateSummary) -> Self {
        Self {
            moved_count: s.moved_count,
            failed_count: s.failed_count,
            skipped_active: s.skipped_active,
            new_dir: s.new_dir,
        }
    }
}

pub struct AppUpdateDto {
    pub version_name: String,
    pub version_code: u32,
    pub abi: String,
    pub filename: String,
    pub sha256: String,
    pub size_bytes: i64,
    pub modified_ms: i64,
    pub pc_name: String,
}

impl From<(AppUpdateInfo, String)> for AppUpdateDto {
    fn from((info, pc_name): (AppUpdateInfo, String)) -> Self {
        Self {
            version_name: info.version_name,
            version_code: info.version_code,
            abi: info.abi,
            filename: info.filename,
            sha256: info.sha256,
            size_bytes: info.size_bytes as i64,
            modified_ms: info.modified_ms,
            pc_name,
        }
    }
}

pub struct CachedMediaBundleDto {
    pub details: Option<MediaDetailsDto>,
    pub episodes: Vec<EpisodeDto>,
    pub in_library: bool,
}

impl From<CachedMediaBundle> for CachedMediaBundleDto {
    fn from(b: CachedMediaBundle) -> Self {
        Self {
            details: b.details.map(Into::into),
            episodes: b.episodes.into_iter().map(Into::into).collect(),
            in_library: b.in_library,
        }
    }
}

pub struct LibraryDuplicateMatchDto {
    pub media: MediaRefDto,
    pub details: Option<MediaDetailsDto>,
    pub episode_count: u32,
    pub match_reason: String,
    pub similarity_percent: u32,
}

impl From<LibraryDuplicateMatch> for LibraryDuplicateMatchDto {
    fn from(m: LibraryDuplicateMatch) -> Self {
        Self {
            media: m.media.into(),
            details: m.details.map(Into::into),
            episode_count: m.episode_count,
            match_reason: m.match_reason,
            similarity_percent: u32::from(m.similarity_percent),
        }
    }
}
