use std::collections::HashMap;
use std::io::{Read, Seek, SeekFrom};
use std::net::SocketAddr;
use std::path::{Component, Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::{SystemTime, UNIX_EPOCH};

use axum::body::Body;
use axum::extract::{Path as AxumPath, Query, State};
use axum::http::header::{
    ACCEPT_RANGES, AUTHORIZATION, CONTENT_LENGTH, CONTENT_RANGE, CONTENT_TYPE, RANGE,
};
use axum::http::{HeaderMap, HeaderValue, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::{get, post};
use axum::{Json, Router};
use hyper_util::rt::{TokioExecutor, TokioIo};
use hyper_util::server::conn::auto::Builder as HyperBuilder;
use hyper_util::service::TowerToHyperService;
use lumen_db::Database;
use lumen_download::{DownloadItem, DownloadManager};
use lumen_sync::{apply_remote_changes, changes_since, HlcClock};
use rand::RngCore;
use rusqlite::OptionalExtension;
use serde::Deserialize;
use tokio::net::TcpListener;
use tokio::sync::oneshot;
use tokio_rustls::TlsAcceptor;

use crate::distribution::{
    read_hub_extension_wasm, resolve_android_apk_path, resolve_android_update,
    resolve_hub_extensions, ApkHashCache,
};
use crate::mdns::{detect_lan_ipv4, MdnsAdvertiser};
use crate::tls::{build_server_config, load_or_create_cert, sha256_of_bytes};
use crate::types::{
    HubError, HubStatusResponse, PairRequest, PairResponse, PairingQrPayload, PeerInfo,
    RemoteDownloadRequest, RemoteFileInfo, ScheduleUpdateItem, SyncChangesRequest,
    SyncChangesResponse, SyncPushResponse,
};

const PAIRING_TTL_MS: i64 = 5 * 60 * 1000;
const MAX_RANGE_CHUNK: u64 = 8 * 1024 * 1024;

#[derive(Clone)]
struct ServerState {
    db_path: PathBuf,
    pc_name: String,
    cert_sha256: String,
    port: u16,
    downloads: DownloadManager,
    clock: Arc<HlcClock>,
    pairing_codes: Arc<Mutex<HashMap<String, i64>>>,
    apk_hash_cache: ApkHashCache,
}

pub struct HubServer {
    pub host: String,
    pub port: u16,
    pub cert_sha256: String,
    pub pc_name: String,
    state: ServerState,
    shutdown_tx: Option<oneshot::Sender<()>>,
    server_thread: Option<std::thread::JoinHandle<()>>,
    _mdns: Option<MdnsAdvertiser>,
}

impl HubServer {
    pub fn start(
        bind_addr: &str,
        hub_dir: &Path,
        db_path: PathBuf,
        pc_name: String,
        downloads: DownloadManager,
        clock: Arc<HlcClock>,
        enable_mdns: bool,
    ) -> Result<Self, HubError> {
        let lan_ip = detect_lan_ipv4();
        let san_hosts = vec![lan_ip.clone(), "127.0.0.1".to_string()];
        let cert = load_or_create_cert(hub_dir, &san_hosts)?;
        let cert_sha256 = cert.sha256_hex.clone();
        let tls_cfg = build_server_config(cert)?;
        let acceptor = TlsAcceptor::from(tls_cfg);

        let rt = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .enable_all()
            .build()?;

        let (listener, local_addr): (TcpListener, SocketAddr) = rt.block_on(async {
            let l = TcpListener::bind(bind_addr).await?;
            let a = l.local_addr()?;
            Ok::<_, std::io::Error>((l, a))
        })?;

        let port = local_addr.port();
        let state = ServerState {
            db_path,
            pc_name: pc_name.clone(),
            cert_sha256: cert_sha256.clone(),
            port,
            downloads,
            clock,
            pairing_codes: Arc::new(Mutex::new(HashMap::new())),
            apk_hash_cache: Arc::new(Mutex::new(HashMap::new())),
        };

        let router = build_router(state.clone());
        let (shutdown_tx, mut shutdown_rx) = oneshot::channel::<()>();

        let server_thread = std::thread::spawn(move || {
            rt.block_on(async move {
                loop {
                    tokio::select! {
                        _ = &mut shutdown_rx => break,
                        accepted = listener.accept() => {
                            let Ok((stream, _peer)) = accepted else { continue; };
                            let acc = acceptor.clone();
                            let app = router.clone();
                            tokio::spawn(async move {
                                let Ok(tls_stream) = acc.accept(stream).await else { return; };
                                let io = TokioIo::new(tls_stream);
                                let svc = TowerToHyperService::new(app);
                                let _ = HyperBuilder::new(TokioExecutor::new())
                                    .serve_connection(io, svc)
                                    .await;
                            });
                        }
                    }
                }
                drop(listener);
            });
            rt.shutdown_timeout(std::time::Duration::from_millis(400));
        });

        let mdns = if enable_mdns {
            MdnsAdvertiser::start(&pc_name, &lan_ip, port, &cert_sha256)
        } else {
            None
        };

        let host = if local_addr.ip().is_loopback() {
            "127.0.0.1".to_string()
        } else {
            lan_ip
        };

        Ok(Self {
            host,
            port,
            cert_sha256,
            pc_name,
            state,
            shutdown_tx: Some(shutdown_tx),
            server_thread: Some(server_thread),
            _mdns: mdns,
        })
    }

    /// Generates a fresh one-time pairing code valid for 5 minutes and returns the QR payload.
    pub fn generate_pairing_qr(&self) -> Result<PairingQrPayload, HubError> {
        let mut raw = [0u8; 4];
        rand::thread_rng().fill_bytes(&mut raw);
        let code_num = u32::from_be_bytes(raw) % 1_000_000;
        let code = format!("{code_num:06}");
        let expires_at_ms = now_ms() + PAIRING_TTL_MS;

        let mut guard = self
            .state
            .pairing_codes
            .lock()
            .map_err(|_| HubError::Message("gagal mengunci kode pairing".to_string()))?;
        let now = now_ms();
        guard.retain(|_, exp| *exp > now);
        guard.insert(code.clone(), expires_at_ms);

        Ok(PairingQrPayload {
            host: self.host.clone(),
            port: self.port,
            cert_sha256: self.cert_sha256.clone(),
            pairing_code: code,
            pc_name: self.pc_name.clone(),
            expires_at_ms,
        })
    }

    pub fn list_peers(&self) -> Result<Vec<PeerInfo>, HubError> {
        list_peers_db(&self.state.db_path)
    }

    pub fn forget_peer(&self, device_id: &str) -> Result<(), HubError> {
        let db = Database::open(&self.state.db_path)?;
        db.connection()
            .execute("DELETE FROM peer WHERE device_id = ?1", [device_id])?;
        Ok(())
    }

    pub fn rename_peer(&self, device_id: &str, new_name: &str) -> Result<(), HubError> {
        let clean = new_name.trim();
        if clean.is_empty() {
            return Err(HubError::Message("nama perangkat wajib diisi".to_string()));
        }
        let db = Database::open(&self.state.db_path)?;
        let changed = db.connection().execute(
            "UPDATE peer SET name = ?1 WHERE device_id = ?2",
            rusqlite::params![clean, device_id],
        )?;
        if changed == 0 {
            return Err(HubError::Message("perangkat tidak ditemukan".to_string()));
        }
        Ok(())
    }

    pub fn status(&self) -> HubStatusResponse {
        let count = self.list_peers().map(|v| v.len()).unwrap_or(0);
        HubStatusResponse {
            pc_name: self.pc_name.clone(),
            version: env!("CARGO_PKG_VERSION").to_string(),
            cert_sha256: self.cert_sha256.clone(),
            port: self.port,
            peer_count: count,
            free_disk_bytes: None,
        }
    }
}

impl Drop for HubServer {
    fn drop(&mut self) {
        self._mdns.take();
        if let Some(tx) = self.shutdown_tx.take() {
            let _ = tx.send(());
        }
        if let Some(handle) = self.server_thread.take() {
            let _ = handle.join();
        }
    }
}

fn build_router(state: ServerState) -> Router {
    Router::new()
        .route("/v1/pair", post(handle_pair))
        .route("/v1/status", get(handle_status))
        .route(
            "/v1/downloads",
            post(handle_post_download).get(handle_get_downloads),
        )
        .route(
            "/v1/downloads/:download_id/pause",
            post(handle_pause_download),
        )
        .route(
            "/v1/downloads/:download_id/resume",
            post(handle_resume_download),
        )
        .route(
            "/v1/downloads/:download_id/cancel",
            post(handle_cancel_download),
        )
        .route("/v1/library/files", get(handle_library_files))
        .route("/v1/files/:download_id/*rest", get(handle_stream_file))
        .route(
            "/v1/sync/changes",
            get(handle_sync_pull).post(handle_sync_push),
        )
        .route("/v1/schedule/updates", get(handle_schedule_updates))
        .route("/v1/extensions/index", get(handle_extensions_index))
        .route("/v1/extensions/wasm/:ext_id", get(handle_extension_wasm))
        .route("/v1/app/update", get(handle_app_update))
        .route("/v1/app/apk/:abi", get(handle_app_apk))
        .with_state(state)
}

async fn handle_pair(State(state): State<ServerState>, Json(req): Json<PairRequest>) -> Response {
    let code = req.pairing_code.trim().to_string();
    let dev_id = req.device_id.trim().to_string();
    let dev_name = req.device_name.trim().to_string();
    if code.is_empty() || dev_id.is_empty() {
        return (StatusCode::BAD_REQUEST, "pairing_code dan device_id wajib").into_response();
    }

    let valid = {
        let Ok(mut guard) = state.pairing_codes.lock() else {
            return StatusCode::INTERNAL_SERVER_ERROR.into_response();
        };
        match guard.remove(&code) {
            Some(exp) => exp >= now_ms(),
            None => false,
        }
    };
    if !valid {
        return (
            StatusCode::UNAUTHORIZED,
            "kode pairing tidak valid atau kedaluwarsa",
        )
            .into_response();
    }

    let mut token_bytes = [0u8; 32];
    rand::thread_rng().fill_bytes(&mut token_bytes);
    let token = hex::encode(token_bytes);
    let token_hash = sha256_of_bytes(token.as_bytes());

    let display_name = if dev_name.is_empty() {
        dev_id.clone()
    } else {
        dev_name
    };

    let Ok(db) = Database::open(&state.db_path) else {
        return StatusCode::INTERNAL_SERVER_ERROR.into_response();
    };
    if db
        .connection()
        .execute(
            "INSERT INTO peer (device_id, name, token_hash, cert_fingerprint, last_sync_hlc)
             VALUES (?1, ?2, ?3, ?4, NULL)
             ON CONFLICT(device_id) DO UPDATE SET
               name = excluded.name,
               token_hash = excluded.token_hash,
               cert_fingerprint = excluded.cert_fingerprint",
            rusqlite::params![dev_id, display_name, token_hash, state.cert_sha256],
        )
        .is_err()
    {
        return StatusCode::INTERNAL_SERVER_ERROR.into_response();
    }

    Json(PairResponse {
        device_token: token,
        pc_name: state.pc_name,
        cert_sha256: state.cert_sha256,
    })
    .into_response()
}

fn require_peer(state: &ServerState, headers: &HeaderMap) -> Result<String, StatusCode> {
    let raw = headers
        .get(AUTHORIZATION)
        .and_then(|v| v.to_str().ok())
        .ok_or(StatusCode::UNAUTHORIZED)?;
    let token = raw
        .strip_prefix("Bearer ")
        .or_else(|| raw.strip_prefix("bearer "))
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .ok_or(StatusCode::UNAUTHORIZED)?;
    let hash = sha256_of_bytes(token.as_bytes());
    let db = Database::open(&state.db_path).map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;
    let peer_id: Option<String> = db
        .connection()
        .query_row(
            "SELECT device_id FROM peer WHERE token_hash = ?1",
            [hash],
            |r| r.get(0),
        )
        .optional()
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;
    peer_id.ok_or(StatusCode::UNAUTHORIZED)
}

async fn handle_status(State(state): State<ServerState>, headers: HeaderMap) -> Response {
    if let Err(code) = require_peer(&state, &headers) {
        return code.into_response();
    }
    let count = list_peers_db(&state.db_path).map(|v| v.len()).unwrap_or(0);
    Json(HubStatusResponse {
        pc_name: state.pc_name,
        version: env!("CARGO_PKG_VERSION").to_string(),
        cert_sha256: state.cert_sha256,
        port: state.port,
        peer_count: count,
        free_disk_bytes: None,
    })
    .into_response()
}

async fn handle_post_download(
    State(state): State<ServerState>,
    headers: HeaderMap,
    Json(req): Json<RemoteDownloadRequest>,
) -> Response {
    if let Err(code) = require_peer(&state, &headers) {
        return code.into_response();
    }
    // Ensure media exists in PC Library before invoking DownloadManager::enqueue (which enforces Library gate).
    if let Ok(db) = Database::open(&state.db_path) {
        let now = now_ms();
        let _ = db.connection().execute(
            "INSERT INTO media (source_id, remote_id, kind, title, cover_url, url, updated_at)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)
             ON CONFLICT(source_id, remote_id) DO UPDATE SET
               title = excluded.title,
               cover_url = COALESCE(excluded.cover_url, media.cover_url),
               url = excluded.url,
               updated_at = excluded.updated_at",
            rusqlite::params![
                req.media.source_id,
                req.media.id,
                req.media.kind.as_str(),
                req.media.title,
                req.media.cover_url,
                req.media.url,
                now
            ],
        );
        if let Ok(mid) = db.connection().query_row(
            "SELECT id FROM media WHERE source_id = ?1 AND remote_id = ?2",
            rusqlite::params![req.media.source_id, req.media.id],
            |r| r.get::<_, i64>(0),
        ) {
            let _ = db.connection().execute(
                "INSERT OR IGNORE INTO library_entry (media_id, added_at) VALUES (?1, ?2)",
                rusqlite::params![mid, now],
            );
        }
    }

    match state.downloads.enqueue(
        &req.media,
        &req.episode,
        req.quality.as_deref(),
        req.server.as_deref(),
    ) {
        Ok(item) => (StatusCode::ACCEPTED, Json(item)).into_response(),
        Err(err) => (StatusCode::BAD_REQUEST, err.to_string()).into_response(),
    }
}

async fn handle_get_downloads(State(state): State<ServerState>, headers: HeaderMap) -> Response {
    if let Err(code) = require_peer(&state, &headers) {
        return code.into_response();
    }
    match state.downloads.list_downloads(None) {
        Ok(list) => Json::<Vec<DownloadItem>>(list).into_response(),
        Err(err) => (StatusCode::INTERNAL_SERVER_ERROR, err.to_string()).into_response(),
    }
}

async fn handle_pause_download(
    State(state): State<ServerState>,
    headers: HeaderMap,
    AxumPath(download_id): AxumPath<i64>,
) -> Response {
    if let Err(code) = require_peer(&state, &headers) {
        return code.into_response();
    }
    match state.downloads.pause(download_id) {
        Ok(()) => StatusCode::OK.into_response(),
        Err(err) => (StatusCode::BAD_REQUEST, err.to_string()).into_response(),
    }
}

async fn handle_resume_download(
    State(state): State<ServerState>,
    headers: HeaderMap,
    AxumPath(download_id): AxumPath<i64>,
) -> Response {
    if let Err(code) = require_peer(&state, &headers) {
        return code.into_response();
    }
    match state.downloads.resume(download_id) {
        Ok(()) => StatusCode::OK.into_response(),
        Err(err) => (StatusCode::BAD_REQUEST, err.to_string()).into_response(),
    }
}

async fn handle_cancel_download(
    State(state): State<ServerState>,
    headers: HeaderMap,
    AxumPath(download_id): AxumPath<i64>,
) -> Response {
    if let Err(code) = require_peer(&state, &headers) {
        return code.into_response();
    }
    match state.downloads.cancel(download_id) {
        Ok(()) => StatusCode::OK.into_response(),
        Err(err) => (StatusCode::BAD_REQUEST, err.to_string()).into_response(),
    }
}

async fn handle_library_files(State(state): State<ServerState>, headers: HeaderMap) -> Response {
    if let Err(code) = require_peer(&state, &headers) {
        return code.into_response();
    }
    let Ok(list) = state.downloads.list_downloads(None) else {
        return StatusCode::INTERNAL_SERVER_ERROR.into_response();
    };
    let mut files = Vec::new();
    for item in list {
        if item.state != "done" {
            continue;
        }
        let Some(p) = item.path else { continue };
        let path = Path::new(&p);
        if !path.exists() {
            continue;
        }
        let entry_file = path
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("video.mp4")
            .to_string();
        let is_hls = entry_file.to_ascii_lowercase().ends_with(".m3u8");
        let size_bytes = std::fs::metadata(path).map(|m| m.len()).unwrap_or(0);
        files.push(RemoteFileInfo {
            download_id: item.id,
            source_id: item.media.source_id,
            media_id: item.media.id,
            episode_id: item.episode_id,
            episode_number: item.episode_number,
            entry_file,
            is_hls,
            quality: item.quality,
            server: item.server,
            size_bytes,
        });
    }
    Json(files).into_response()
}

async fn handle_stream_file(
    State(state): State<ServerState>,
    method: axum::http::Method,
    AxumPath((download_id, rest)): AxumPath<(i64, String)>,
    headers: HeaderMap,
) -> Response {
    if let Err(code) = require_peer(&state, &headers) {
        return code.into_response();
    }
    let Ok(db) = Database::open(&state.db_path) else {
        return StatusCode::INTERNAL_SERVER_ERROR.into_response();
    };
    let stored_path: Option<String> = db
        .connection()
        .query_row(
            "SELECT path FROM download WHERE id = ?1 AND state = 'done'",
            [download_id],
            |r| r.get(0),
        )
        .optional()
        .ok()
        .flatten();
    let Some(base_file) = stored_path else {
        return StatusCode::NOT_FOUND.into_response();
    };
    let base_path = Path::new(&base_file);
    let Some(base_dir) = base_path.parent() else {
        return StatusCode::NOT_FOUND.into_response();
    };

    // Sanitize relative subpath against directory traversal.
    let rel = Path::new(rest.trim_start_matches('/'));
    if rel.as_os_str().is_empty() || rel.components().any(|c| !matches!(c, Component::Normal(_))) {
        return StatusCode::FORBIDDEN.into_response();
    }
    let target = base_dir.join(rel);
    let Ok(meta) = std::fs::metadata(&target) else {
        return StatusCode::NOT_FOUND.into_response();
    };
    if !meta.is_file() {
        return StatusCode::NOT_FOUND.into_response();
    }
    let total = meta.len();
    let mime = guess_mime(&target);

    if method == axum::http::Method::HEAD {
        let mut resp = Response::new(Body::empty());
        let h = resp.headers_mut();
        h.insert(ACCEPT_RANGES, HeaderValue::from_static("bytes"));
        h.insert(CONTENT_TYPE, HeaderValue::from_static(mime));
        if let Ok(v) = HeaderValue::from_str(&total.to_string()) {
            h.insert(CONTENT_LENGTH, v);
        }
        return resp;
    }

    let range_hdr = headers.get(RANGE).and_then(|v| v.to_str().ok());
    if let Some(raw_range) = range_hdr {
        let Some((start, end)) = parse_byte_range(raw_range, total) else {
            let mut resp = StatusCode::RANGE_NOT_SATISFIABLE.into_response();
            if let Ok(v) = HeaderValue::from_str(&format!("bytes */{total}")) {
                resp.headers_mut().insert(CONTENT_RANGE, v);
            }
            return resp;
        };
        let capped_end = end
            .min(start.saturating_add(MAX_RANGE_CHUNK - 1))
            .min(total - 1);
        let len = (capped_end - start + 1) as usize;
        let Ok(bytes) = read_file_slice(&target, start, len) else {
            return StatusCode::INTERNAL_SERVER_ERROR.into_response();
        };
        let mut resp = Response::new(Body::from(bytes));
        *resp.status_mut() = StatusCode::PARTIAL_CONTENT;
        let h = resp.headers_mut();
        h.insert(ACCEPT_RANGES, HeaderValue::from_static("bytes"));
        h.insert(CONTENT_TYPE, HeaderValue::from_static(mime));
        if let Ok(v) = HeaderValue::from_str(&format!("bytes {start}-{capped_end}/{total}")) {
            h.insert(CONTENT_RANGE, v);
        }
        if let Ok(v) = HeaderValue::from_str(&len.to_string()) {
            h.insert(CONTENT_LENGTH, v);
        }
        return resp;
    }

    let Ok(bytes) = std::fs::read(&target) else {
        return StatusCode::INTERNAL_SERVER_ERROR.into_response();
    };
    let mut resp = Response::new(Body::from(bytes));
    let h = resp.headers_mut();
    h.insert(ACCEPT_RANGES, HeaderValue::from_static("bytes"));
    h.insert(CONTENT_TYPE, HeaderValue::from_static(mime));
    if let Ok(v) = HeaderValue::from_str(&total.to_string()) {
        h.insert(CONTENT_LENGTH, v);
    }
    resp
}

#[derive(Deserialize)]
struct SinceQuery {
    since: Option<String>,
}

async fn handle_sync_pull(
    State(state): State<ServerState>,
    Query(q): Query<SinceQuery>,
    headers: HeaderMap,
) -> Response {
    if let Err(code) = require_peer(&state, &headers) {
        return code.into_response();
    }
    match changes_since(&state.db_path, q.since.as_deref()) {
        Ok(changes) => Json(SyncChangesResponse { changes }).into_response(),
        Err(err) => (StatusCode::INTERNAL_SERVER_ERROR, err.to_string()).into_response(),
    }
}

async fn handle_sync_push(
    State(state): State<ServerState>,
    headers: HeaderMap,
    Json(req): Json<SyncChangesRequest>,
) -> Response {
    let peer_id = match require_peer(&state, &headers) {
        Ok(id) => id,
        Err(code) => return code.into_response(),
    };
    match apply_remote_changes(&state.db_path, &req.changes, &state.clock, now_ms()) {
        Ok(report) => {
            if let Some(ref latest) = report.latest_hlc {
                if let Ok(db) = Database::open(&state.db_path) {
                    let _ = db.connection().execute(
                        "UPDATE peer SET last_sync_hlc = ?2 WHERE device_id = ?1",
                        rusqlite::params![peer_id, latest],
                    );
                }
            }
            Json(SyncPushResponse { report }).into_response()
        }
        Err(err) => (StatusCode::BAD_REQUEST, err.to_string()).into_response(),
    }
}

#[derive(Deserialize)]
struct ScheduleSinceQuery {
    since: Option<i64>,
}

async fn handle_schedule_updates(
    State(state): State<ServerState>,
    Query(q): Query<ScheduleSinceQuery>,
    headers: HeaderMap,
) -> Response {
    if let Err(code) = require_peer(&state, &headers) {
        return code.into_response();
    }
    let since_ts = q.since.unwrap_or(0);
    let Ok(db) = Database::open(&state.db_path) else {
        return StatusCode::INTERNAL_SERVER_ERROR.into_response();
    };
    let Ok(mut stmt) = db.connection().prepare(
        "SELECT m.source_id, m.remote_id, r.episode_number, r.detected_at
         FROM release_observation r
         INNER JOIN media m ON m.id = r.media_id
         WHERE r.detected_at > ?1
         ORDER BY r.detected_at DESC
         LIMIT 100",
    ) else {
        return StatusCode::INTERNAL_SERVER_ERROR.into_response();
    };
    let items: Vec<ScheduleUpdateItem> = stmt
        .query_map([since_ts], |r| {
            Ok(ScheduleUpdateItem {
                source_id: r.get(0)?,
                media_id: r.get(1)?,
                episode_number: r.get::<_, f64>(2)? as f32,
                detected_at: r.get(3)?,
            })
        })
        .map(|rows| rows.filter_map(Result::ok).collect())
        .unwrap_or_default();
    Json(items).into_response()
}

async fn handle_extensions_index(State(state): State<ServerState>, headers: HeaderMap) -> Response {
    if let Err(code) = require_peer(&state, &headers) {
        return code.into_response();
    }
    match resolve_hub_extensions(&state.db_path) {
        Some(catalog) => Json(catalog).into_response(),
        None => (
            StatusCode::NOT_FOUND,
            "katalog ekstensi lokal tidak tersedia di PC Hub",
        )
            .into_response(),
    }
}

async fn handle_extension_wasm(
    State(state): State<ServerState>,
    AxumPath(ext_id): AxumPath<String>,
    headers: HeaderMap,
) -> Response {
    if let Err(code) = require_peer(&state, &headers) {
        return code.into_response();
    }
    match read_hub_extension_wasm(&state.db_path, &ext_id) {
        Ok(bytes) => {
            let len = bytes.len();
            let mut resp = Response::new(Body::from(bytes));
            let h = resp.headers_mut();
            h.insert(CONTENT_TYPE, HeaderValue::from_static("application/wasm"));
            if let Ok(v) = HeaderValue::from_str(&len.to_string()) {
                h.insert(CONTENT_LENGTH, v);
            }
            resp
        }
        Err(err) => (StatusCode::NOT_FOUND, err.to_string()).into_response(),
    }
}

#[derive(Deserialize)]
struct AppUpdateQuery {
    abi: Option<String>,
}

async fn handle_app_update(
    State(state): State<ServerState>,
    Query(q): Query<AppUpdateQuery>,
    headers: HeaderMap,
) -> Response {
    if let Err(code) = require_peer(&state, &headers) {
        return code.into_response();
    }
    let abi = q
        .abi
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or("arm64-v8a");
    match resolve_android_update(&state.db_path, abi, &state.apk_hash_cache) {
        Some(info) => Json(info).into_response(),
        None => (
            StatusCode::NOT_FOUND,
            "berkas APK Android tidak tersedia di PC Hub",
        )
            .into_response(),
    }
}

async fn handle_app_apk(
    State(state): State<ServerState>,
    AxumPath(abi): AxumPath<String>,
    headers: HeaderMap,
) -> Response {
    if let Err(code) = require_peer(&state, &headers) {
        return code.into_response();
    }
    let Some(path) = resolve_android_apk_path(&state.db_path, abi.trim()) else {
        return (
            StatusCode::NOT_FOUND,
            "berkas APK Android tidak tersedia di PC Hub",
        )
            .into_response();
    };
    let Ok(bytes) = tokio::fs::read(&path).await else {
        return StatusCode::INTERNAL_SERVER_ERROR.into_response();
    };
    let len = bytes.len();
    let mut resp = Response::new(Body::from(bytes));
    let h = resp.headers_mut();
    h.insert(
        CONTENT_TYPE,
        HeaderValue::from_static("application/vnd.android.package-archive"),
    );
    if let Ok(v) = HeaderValue::from_str(&len.to_string()) {
        h.insert(CONTENT_LENGTH, v);
    }
    resp
}

pub fn list_peers_db(db_path: &Path) -> Result<Vec<PeerInfo>, HubError> {
    let db = Database::open(db_path)?;
    let mut stmt = db.connection().prepare(
        "SELECT device_id, name, cert_fingerprint, last_sync_hlc FROM peer ORDER BY name ASC",
    )?;
    let rows = stmt
        .query_map([], |r| {
            Ok(PeerInfo {
                device_id: r.get(0)?,
                name: r.get(1)?,
                cert_fingerprint: r.get(2)?,
                last_sync_hlc: r.get(3)?,
            })
        })?
        .collect::<Result<Vec<_>, _>>()?;
    Ok(rows)
}

fn parse_byte_range(header: &str, total: u64) -> Option<(u64, u64)> {
    if total == 0 {
        return None;
    }
    let spec = header.trim().strip_prefix("bytes=")?;
    let first = spec.split(',').next()?.trim();
    let (start_s, end_s) = first.split_once('-')?;
    if start_s.is_empty() {
        let suffix = end_s.trim().parse::<u64>().ok()?;
        if suffix == 0 {
            return None;
        }
        let start = total.saturating_sub(suffix);
        Some((start, total - 1))
    } else {
        let start = start_s.trim().parse::<u64>().ok()?;
        if start >= total {
            return None;
        }
        let end = if end_s.trim().is_empty() {
            total - 1
        } else {
            end_s.trim().parse::<u64>().ok()?.min(total - 1)
        };
        if end < start {
            return None;
        }
        Some((start, end))
    }
}

fn read_file_slice(path: &Path, start: u64, len: usize) -> std::io::Result<Vec<u8>> {
    let mut f = std::fs::File::open(path)?;
    f.seek(SeekFrom::Start(start))?;
    let mut buf = vec![0u8; len];
    f.read_exact(&mut buf)?;
    Ok(buf)
}

fn guess_mime(path: &Path) -> &'static str {
    match path
        .extension()
        .and_then(|e| e.to_str())
        .map(|s| s.to_ascii_lowercase())
        .as_deref()
    {
        Some("mp4") => "video/mp4",
        Some("m3u8") => "application/vnd.apple.mpegurl",
        Some("ts") => "video/mp2t",
        Some("vtt") => "text/vtt; charset=utf-8",
        Some("srt") => "application/x-subrip",
        Some("ass") => "text/plain; charset=utf-8",
        _ => "application/octet-stream",
    }
}

fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}
