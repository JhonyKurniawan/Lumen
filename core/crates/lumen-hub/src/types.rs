use lumen_model::{Episode, MediaRef, RepoExtensionEntry};
use lumen_sync::{MergeReport, SyncChange};
use serde::{Deserialize, Serialize};
use thiserror::Error;

#[derive(Debug, Error)]
pub enum HubError {
    #[error("kesalahan basis data: {0}")]
    Db(#[from] lumen_db::DbError),
    #[error("kesalahan SQLite: {0}")]
    Sqlite(#[from] rusqlite::Error),
    #[error("kesalahan IO: {0}")]
    Io(#[from] std::io::Error),
    #[error("kesalahan TLS: {0}")]
    Tls(String),
    #[error("kesalahan jaringan hub: {0}")]
    Http(#[from] reqwest::Error),
    #[error("kesalahan JSON: {0}")]
    Json(#[from] serde_json::Error),
    #[error("kesalahan sinkronisasi: {0}")]
    Sync(#[from] lumen_sync::SyncError),
    #[error("perangkat belum dipasangkan atau token ditolak")]
    Unauthorized,
    #[error("kode pairing tidak valid atau sudah kedaluwarsa")]
    InvalidPairingCode,
    #[error("{0}")]
    Message(String),
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PairingQrPayload {
    pub host: String,
    pub port: u16,
    pub cert_sha256: String,
    pub pairing_code: String,
    pub pc_name: String,
    pub expires_at_ms: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PairRequest {
    pub pairing_code: String,
    pub device_id: String,
    pub device_name: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PairResponse {
    pub device_token: String,
    pub pc_name: String,
    pub cert_sha256: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PairedHubCredentials {
    pub host: String,
    pub port: u16,
    pub cert_sha256: String,
    pub device_token: String,
    pub pc_name: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HubStatusResponse {
    pub pc_name: String,
    pub version: String,
    pub cert_sha256: String,
    pub port: u16,
    pub peer_count: usize,
    pub free_disk_bytes: Option<u64>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PeerInfo {
    pub device_id: String,
    pub name: String,
    pub cert_fingerprint: String,
    pub last_sync_hlc: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RemoteDownloadRequest {
    pub media: MediaRef,
    pub episode: Episode,
    pub quality: Option<String>,
    pub server: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RemoteFileInfo {
    pub download_id: i64,
    pub source_id: String,
    pub media_id: String,
    pub episode_id: String,
    pub episode_number: f32,
    pub entry_file: String,
    pub is_hls: bool,
    pub quality: Option<String>,
    pub server: Option<String>,
    pub size_bytes: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SyncChangesRequest {
    pub changes: Vec<SyncChange>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SyncChangesResponse {
    pub changes: Vec<SyncChange>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SyncPushResponse {
    pub report: MergeReport,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ScheduleUpdateItem {
    pub source_id: String,
    pub media_id: String,
    pub episode_number: f32,
    pub detected_at: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DiscoveredHub {
    pub pc_name: String,
    pub host: String,
    pub port: u16,
    pub cert_sha256: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SyncSummary {
    pub pushed: usize,
    pub pulled_applied: usize,
    pub pulled_stale: usize,
    pub pulled_duplicate: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HubExtensionCatalog {
    pub repo_name: String,
    pub public_key: String,
    pub extensions: Vec<RepoExtensionEntry>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AppUpdateInfo {
    pub version_name: String,
    pub version_code: u32,
    pub abi: String,
    pub filename: String,
    pub sha256: String,
    pub size_bytes: u64,
    pub modified_ms: i64,
}
