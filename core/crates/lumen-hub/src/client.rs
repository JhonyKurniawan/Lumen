use std::io::{Read, Write};
use std::net::TcpListener;
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::Duration;

use lumen_download::{DownloadItem, DownloadManager};
use lumen_model::Episode;
use lumen_sync::{apply_remote_changes, changes_since, HlcClock, SyncChange};
use reqwest::blocking::Client;
use reqwest::header::{AUTHORIZATION, CONTENT_RANGE, CONTENT_TYPE, RANGE};
use reqwest::StatusCode;
use sha2::{Digest, Sha256};

use crate::distribution::{is_safe_ext_id, is_valid_abi};
use crate::tls::build_pinned_client_config;
use crate::types::{
    AppUpdateInfo, HubError, HubExtensionCatalog, HubStatusResponse, PairRequest, PairResponse,
    PairedHubCredentials, PairingQrPayload, RemoteDownloadRequest, RemoteFileInfo,
    ScheduleUpdateItem, SyncChangesRequest, SyncChangesResponse, SyncPushResponse, SyncSummary,
};

#[derive(Clone)]
pub struct HubClient {
    creds: PairedHubCredentials,
    http: Client,
}

impl HubClient {
    /// Connects to a PC Hub using the SHA-256 certificate pin inside `qr_json` and exchanges
    /// the one-time pairing code for a `device_token`.
    pub fn pair_with_qr(
        qr: &PairingQrPayload,
        device_id: &str,
        device_name: &str,
    ) -> Result<PairedHubCredentials, HubError> {
        let http = build_pinned_http(&qr.cert_sha256, Duration::from_secs(10))?;
        let url = format!("https://{}:{}/v1/pair", qr.host, qr.port);
        let resp = http
            .post(url)
            .json(&PairRequest {
                pairing_code: qr.pairing_code.clone(),
                device_id: device_id.to_string(),
                device_name: device_name.to_string(),
            })
            .send()?;

        if resp.status() == StatusCode::UNAUTHORIZED {
            return Err(HubError::InvalidPairingCode);
        }
        if !resp.status().is_success() {
            return Err(HubError::Message(format!(
                "pairing ditolak server (HTTP {})",
                resp.status().as_u16()
            )));
        }
        let body: PairResponse = resp.json()?;
        Ok(PairedHubCredentials {
            host: qr.host.clone(),
            port: qr.port,
            cert_sha256: body.cert_sha256,
            device_token: body.device_token,
            pc_name: body.pc_name,
        })
    }

    pub fn from_credentials(creds: PairedHubCredentials) -> Result<Self, HubError> {
        let http = build_pinned_http(&creds.cert_sha256, Duration::from_secs(15))?;
        Ok(Self { creds, http })
    }

    pub fn credentials(&self) -> &PairedHubCredentials {
        &self.creds
    }

    fn base_url(&self) -> String {
        format!("https://{}:{}", self.creds.host, self.creds.port)
    }

    fn auth_header(&self) -> String {
        format!("Bearer {}", self.creds.device_token)
    }

    pub fn status(&self) -> Result<HubStatusResponse, HubError> {
        let resp = self
            .http
            .get(format!("{}/v1/status", self.base_url()))
            .header(AUTHORIZATION, self.auth_header())
            .send()?;
        map_auth_status(resp.status())?;
        Ok(resp.json()?)
    }

    pub fn request_download(&self, req: &RemoteDownloadRequest) -> Result<DownloadItem, HubError> {
        let resp = self
            .http
            .post(format!("{}/v1/downloads", self.base_url()))
            .header(AUTHORIZATION, self.auth_header())
            .json(req)
            .send()?;
        map_auth_status(resp.status())?;
        Ok(resp.json()?)
    }

    pub fn list_downloads(&self) -> Result<Vec<DownloadItem>, HubError> {
        let resp = self
            .http
            .get(format!("{}/v1/downloads", self.base_url()))
            .header(AUTHORIZATION, self.auth_header())
            .send()?;
        map_auth_status(resp.status())?;
        Ok(resp.json()?)
    }

    pub fn pause_download(&self, download_id: i64) -> Result<(), HubError> {
        self.post_download_action(download_id, "pause")
    }

    pub fn resume_download(&self, download_id: i64) -> Result<(), HubError> {
        self.post_download_action(download_id, "resume")
    }

    pub fn cancel_download(&self, download_id: i64) -> Result<(), HubError> {
        self.post_download_action(download_id, "cancel")
    }

    fn post_download_action(&self, download_id: i64, action: &str) -> Result<(), HubError> {
        let resp = self
            .http
            .post(format!(
                "{}/v1/downloads/{download_id}/{action}",
                self.base_url()
            ))
            .header(AUTHORIZATION, self.auth_header())
            .send()?;
        map_auth_status(resp.status())?;
        if !resp.status().is_success() {
            let status = resp.status();
            let body = resp.text().unwrap_or_default();
            let msg = if body.trim().is_empty() {
                format!("PC Hub gagal memproses {action} (HTTP {status})")
            } else {
                body.trim().to_string()
            };
            return Err(HubError::Message(msg));
        }
        Ok(())
    }

    pub fn list_files(&self) -> Result<Vec<RemoteFileInfo>, HubError> {
        let resp = self
            .http
            .get(format!("{}/v1/library/files", self.base_url()))
            .header(AUTHORIZATION, self.auth_header())
            .send()?;
        map_auth_status(resp.status())?;
        Ok(resp.json()?)
    }

    #[allow(clippy::type_complexity)]
    pub fn fetch_file_range(
        &self,
        download_id: i64,
        entry_file: &str,
        range_header: Option<&str>,
    ) -> Result<(u16, Option<String>, Option<String>, Vec<u8>), HubError> {
        let mut req = self
            .http
            .get(format!(
                "{}/v1/files/{}/{}",
                self.base_url(),
                download_id,
                entry_file.trim_start_matches('/')
            ))
            .header(AUTHORIZATION, self.auth_header());
        if let Some(r) = range_header {
            req = req.header(RANGE, r);
        }
        let resp = req.send()?;
        let status = resp.status().as_u16();
        if status == 401 {
            return Err(HubError::Unauthorized);
        }
        let content_type = resp
            .headers()
            .get(CONTENT_TYPE)
            .and_then(|v| v.to_str().ok())
            .map(str::to_string);
        let content_range = resp
            .headers()
            .get(CONTENT_RANGE)
            .and_then(|v| v.to_str().ok())
            .map(str::to_string);
        let bytes = resp.bytes()?.to_vec();
        Ok((status, content_type, content_range, bytes))
    }

    pub fn sync_pull(&self, since_hlc: Option<&str>) -> Result<Vec<SyncChange>, HubError> {
        let url = match since_hlc.filter(|s| !s.is_empty()) {
            Some(s) => format!("{}/v1/sync/changes?since={s}", self.base_url()),
            None => format!("{}/v1/sync/changes", self.base_url()),
        };
        let resp = self
            .http
            .get(url)
            .header(AUTHORIZATION, self.auth_header())
            .send()?;
        map_auth_status(resp.status())?;
        let body: SyncChangesResponse = resp.json()?;
        Ok(body.changes)
    }

    pub fn sync_push(&self, changes: Vec<SyncChange>) -> Result<SyncPushResponse, HubError> {
        let resp = self
            .http
            .post(format!("{}/v1/sync/changes", self.base_url()))
            .header(AUTHORIZATION, self.auth_header())
            .json(&SyncChangesRequest { changes })
            .send()?;
        map_auth_status(resp.status())?;
        Ok(resp.json()?)
    }

    pub fn schedule_updates(&self, since_ms: i64) -> Result<Vec<ScheduleUpdateItem>, HubError> {
        let resp = self
            .http
            .get(format!(
                "{}/v1/schedule/updates?since={since_ms}",
                self.base_url()
            ))
            .header(AUTHORIZATION, self.auth_header())
            .send()?;
        map_auth_status(resp.status())?;
        Ok(resp.json()?)
    }

    pub fn extensions_index(&self) -> Result<Option<HubExtensionCatalog>, HubError> {
        let resp = self
            .http
            .get(format!("{}/v1/extensions/index", self.base_url()))
            .header(AUTHORIZATION, self.auth_header())
            .send()?;
        if resp.status() == StatusCode::NOT_FOUND {
            return Ok(None);
        }
        map_auth_status(resp.status())?;
        Ok(Some(resp.json()?))
    }

    pub fn download_extension_wasm(&self, ext_id: &str) -> Result<Vec<u8>, HubError> {
        if !is_safe_ext_id(ext_id) {
            return Err(HubError::Message("ID ekstensi tidak valid".to_string()));
        }
        let resp = self
            .http
            .get(format!("{}/v1/extensions/wasm/{ext_id}", self.base_url()))
            .header(AUTHORIZATION, self.auth_header())
            .send()?;
        map_auth_status(resp.status())?;
        Ok(resp.bytes()?.to_vec())
    }

    pub fn check_app_update(&self, abi: &str) -> Result<Option<AppUpdateInfo>, HubError> {
        if !is_valid_abi(abi) {
            return Err(HubError::Message(format!("ABI tidak didukung: {abi}")));
        }
        let resp = self
            .http
            .get(format!("{}/v1/app/update?abi={abi}", self.base_url()))
            .header(AUTHORIZATION, self.auth_header())
            .send()?;
        if resp.status() == StatusCode::NOT_FOUND {
            return Ok(None);
        }
        map_auth_status(resp.status())?;
        Ok(Some(resp.json()?))
    }

    pub fn download_app_apk(
        &self,
        abi: &str,
        dest_path: &Path,
        expected_sha256: Option<&str>,
    ) -> Result<String, HubError> {
        if !is_valid_abi(abi) {
            return Err(HubError::Message(format!("ABI tidak didukung: {abi}")));
        }
        if let Some(parent) = dest_path.parent() {
            std::fs::create_dir_all(parent)?;
        }
        let long_http = build_pinned_http(&self.creds.cert_sha256, Duration::from_secs(180))?;
        let mut resp = long_http
            .get(format!("{}/v1/app/apk/{abi}", self.base_url()))
            .header(AUTHORIZATION, self.auth_header())
            .send()?;
        map_auth_status(resp.status())?;

        let tmp_path = dest_path.with_extension("apk.tmp");
        let mut out = std::fs::File::create(&tmp_path)?;
        let mut hasher = Sha256::new();
        let mut buf = [0u8; 65_536];
        let copy_res: Result<(), HubError> = (|| {
            loop {
                let n = resp.read(&mut buf)?;
                if n == 0 {
                    break;
                }
                hasher.update(&buf[..n]);
                out.write_all(&buf[..n])?;
            }
            out.flush()?;
            Ok(())
        })();
        drop(out);
        if let Err(err) = copy_res {
            let _ = std::fs::remove_file(&tmp_path);
            return Err(err);
        }

        let actual_sha = hex::encode(hasher.finalize());
        if let Some(expected) = expected_sha256.map(str::trim).filter(|s| !s.is_empty()) {
            if !actual_sha.eq_ignore_ascii_case(expected) {
                let _ = std::fs::remove_file(&tmp_path);
                return Err(HubError::Message(
                    "checksum SHA-256 berkas APK tidak cocok".to_string(),
                ));
            }
        }
        if dest_path.exists() {
            let _ = std::fs::remove_file(dest_path);
        }
        std::fs::rename(&tmp_path, dest_path)?;
        Ok(actual_sha)
    }

    /// Runs a full bidirectional HLC+LWW sync between local `db_path` and the paired PC Hub.
    pub fn sync_bidirectional(
        &self,
        db_path: &Path,
        clock: &HlcClock,
        now_ms: i64,
        last_sync_hlc: Option<&str>,
    ) -> Result<(SyncSummary, Option<String>), HubError> {
        let local_changes = changes_since(db_path, last_sync_hlc)?;
        let pushed_count = local_changes.len();
        if !local_changes.is_empty() {
            let _ = self.sync_push(local_changes)?;
        }
        let remote_changes = self.sync_pull(last_sync_hlc)?;
        let report = apply_remote_changes(db_path, &remote_changes, clock, now_ms)?;
        let new_cursor = report
            .latest_hlc
            .or_else(|| last_sync_hlc.map(str::to_string));
        Ok((
            SyncSummary {
                pushed: pushed_count,
                pulled_applied: report.applied,
                pulled_stale: report.skipped_stale,
                pulled_duplicate: report.skipped_duplicate,
            },
            new_cursor,
        ))
    }

    /// Dispatches all local `waiting_pc` downloads to the PC Hub and removes their local
    /// `waiting_pc` placeholder rows once accepted.
    pub fn flush_waiting_pc_downloads(
        &self,
        downloads: &DownloadManager,
    ) -> Result<usize, HubError> {
        let waiting = downloads
            .list_waiting_pc()
            .map_err(|e| HubError::Message(e.to_string()))?;
        let mut sent = 0usize;
        for item in waiting {
            let req = RemoteDownloadRequest {
                media: item.media,
                episode: Episode {
                    id: item.episode_id,
                    number: item.episode_number,
                    title: item.episode_title,
                    released_at: None,
                },
                quality: item.quality,
                server: item.server,
            };
            self.request_download(&req)?;
            downloads
                .remove_download_record(item.id)
                .map_err(|e| HubError::Message(e.to_string()))?;
            sent += 1;
        }
        Ok(sent)
    }
}

/// Local loopback HTTP relay so `media_kit`/`libmpv` can stream & Range-seek files from
/// the paired PC Hub while all LAN traffic stays TLS-encrypted with strict SHA-256 pinning.
pub struct HubStreamRelay {
    pub port: u16,
    stop: Arc<AtomicBool>,
}

impl HubStreamRelay {
    pub fn start(client: HubClient) -> Result<Self, HubError> {
        let listener = TcpListener::bind("127.0.0.1:0")?;
        let port = listener.local_addr()?.port();
        listener.set_nonblocking(true)?;
        let stop = Arc::new(AtomicBool::new(false));
        let stop_bg = Arc::clone(&stop);

        std::thread::spawn(move || {
            while !stop_bg.load(Ordering::SeqCst) {
                match listener.accept() {
                    Ok((mut stream, _)) => {
                        let cli = client.clone();
                        std::thread::spawn(move || {
                            let _ = stream.set_nonblocking(false);
                            handle_relay_conn(&cli, &mut stream);
                        });
                    }
                    Err(ref e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                        std::thread::sleep(Duration::from_millis(15));
                    }
                    Err(_) => break,
                }
            }
        });

        Ok(Self { port, stop })
    }

    pub fn url_for(&self, download_id: i64, entry_file: &str) -> String {
        format!(
            "http://127.0.0.1:{}/v1/files/{}/{}",
            self.port,
            download_id,
            entry_file.trim_start_matches('/')
        )
    }
}

impl Drop for HubStreamRelay {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::SeqCst);
    }
}

fn handle_relay_conn(cli: &HubClient, stream: &mut std::net::TcpStream) {
    const RELAY_CHUNK: u64 = 2 * 1024 * 1024;
    let mut buf = [0u8; 4096];
    let Ok(n) = stream.read(&mut buf) else {
        return;
    };
    let req_str = String::from_utf8_lossy(&buf[..n]);
    let mut first_line = req_str.lines().next().unwrap_or("").split_whitespace();
    let method = first_line.next().unwrap_or("GET");
    let path = first_line.next().unwrap_or("/");
    let range = req_str.lines().find_map(|line| {
        let (k, v) = line.split_once(':')?;
        if k.trim().eq_ignore_ascii_case("range") {
            Some(v.trim().to_string())
        } else {
            None
        }
    });
    let Some(rest) = path.strip_prefix("/v1/files/") else {
        let _ = stream.write_all(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n");
        return;
    };
    let Some((id_s, file)) = rest.split_once('/') else {
        let _ = stream.write_all(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n");
        return;
    };
    let Ok(id) = id_s.parse::<i64>() else {
        let _ = stream.write_all(b"HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\n\r\n");
        return;
    };

    if method.eq_ignore_ascii_case("HEAD") {
        if let Ok((status, ct, cr, body)) = cli.fetch_file_range(id, file, Some("bytes=0-0")) {
            let total = cr
                .as_deref()
                .and_then(|s| s.rsplit('/').next())
                .and_then(|s| s.parse::<u64>().ok())
                .unwrap_or(body.len() as u64);
            let out_status = if status == 206 { 200 } else { status };
            let mut hdr = format!(
                "HTTP/1.1 {out_status} OK\r\nAccept-Ranges: bytes\r\nContent-Length: {total}\r\nConnection: close\r\n"
            );
            if let Some(c) = ct {
                hdr.push_str(&format!("Content-Type: {c}\r\n"));
            }
            hdr.push_str("\r\n");
            let _ = stream.write_all(hdr.as_bytes());
        } else {
            let _ = stream.write_all(b"HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\n\r\n");
        }
        return;
    }

    // Parse client Range if supplied; stream in 2 MiB upstream Range slices so huge movies never OOM.
    let (is_range, req_start, req_end_opt) = match range.as_deref().and_then(parse_req_range) {
        Some((s, e)) => (true, s, e),
        None => (false, 0u64, None),
    };

    let first_end = match req_end_opt {
        Some(e) => e.min(req_start.saturating_add(RELAY_CHUNK - 1)),
        None => req_start.saturating_add(RELAY_CHUNK - 1),
    };
    let first_hdr = format!("bytes={req_start}-{first_end}");
    let Ok((status, ct, cr, first_body)) = cli.fetch_file_range(id, file, Some(&first_hdr)) else {
        let _ = stream.write_all(b"HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\n\r\n");
        return;
    };

    if status != 206 {
        let reason = match status {
            200 => "OK",
            404 => "Not Found",
            416 => "Range Not Satisfiable",
            _ => "Error",
        };
        let mut hdr = format!(
            "HTTP/1.1 {status} {reason}\r\nAccept-Ranges: bytes\r\nContent-Length: {}\r\nConnection: close\r\n",
            first_body.len()
        );
        if let Some(c) = ct {
            hdr.push_str(&format!("Content-Type: {c}\r\n"));
        }
        if let Some(r) = cr {
            hdr.push_str(&format!("Content-Range: {r}\r\n"));
        }
        hdr.push_str("\r\n");
        let _ = stream.write_all(hdr.as_bytes());
        let _ = stream.write_all(&first_body);
        return;
    }

    let total = cr
        .as_deref()
        .and_then(|s| s.rsplit('/').next())
        .and_then(|s| s.parse::<u64>().ok())
        .unwrap_or(req_start + first_body.len() as u64);
    let final_end = req_end_opt
        .unwrap_or_else(|| total.saturating_sub(1))
        .min(total.saturating_sub(1));
    let total_to_send = final_end.saturating_sub(req_start).saturating_add(1);

    let (out_status, reason) = if is_range {
        (206, "Partial Content")
    } else {
        (200, "OK")
    };
    let mut hdr = format!(
        "HTTP/1.1 {out_status} {reason}\r\nAccept-Ranges: bytes\r\nContent-Length: {total_to_send}\r\nConnection: close\r\n"
    );
    if let Some(c) = ct {
        hdr.push_str(&format!("Content-Type: {c}\r\n"));
    }
    if is_range {
        hdr.push_str(&format!(
            "Content-Range: bytes {req_start}-{final_end}/{total}\r\n"
        ));
    }
    hdr.push_str("\r\n");
    if stream.write_all(hdr.as_bytes()).is_err() || stream.write_all(&first_body).is_err() {
        return;
    }

    let mut pos = req_start.saturating_add(first_body.len() as u64);
    while pos <= final_end {
        let next_end = final_end.min(pos.saturating_add(RELAY_CHUNK - 1));
        let rh = format!("bytes={pos}-{next_end}");
        let Ok((st, _, _, chunk)) = cli.fetch_file_range(id, file, Some(&rh)) else {
            break;
        };
        if (st != 206 && st != 200) || chunk.is_empty() {
            break;
        }
        if stream.write_all(&chunk).is_err() {
            break;
        }
        pos = pos.saturating_add(chunk.len() as u64);
    }
}

fn parse_req_range(raw: &str) -> Option<(u64, Option<u64>)> {
    let spec = raw.trim().strip_prefix("bytes=")?;
    let (s, e) = spec.split_once('-')?;
    if s.is_empty() {
        return None;
    }
    let start = s.trim().parse::<u64>().ok()?;
    let end = if e.trim().is_empty() {
        None
    } else {
        Some(e.trim().parse::<u64>().ok()?)
    };
    Some((start, end))
}

fn build_pinned_http(cert_sha256: &str, timeout: Duration) -> Result<Client, HubError> {
    let tls = build_pinned_client_config(cert_sha256)?;
    Ok(Client::builder()
        .use_preconfigured_tls(tls)
        .no_proxy()
        .connect_timeout(Duration::from_millis(1500))
        .timeout(timeout)
        .build()?)
}

fn map_auth_status(status: StatusCode) -> Result<(), HubError> {
    if status == StatusCode::UNAUTHORIZED {
        return Err(HubError::Unauthorized);
    }
    if !status.is_success() {
        return Err(HubError::Message(format!(
            "server hub mengembalikan HTTP {}",
            status.as_u16()
        )));
    }
    Ok(())
}
