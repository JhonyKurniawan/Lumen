use std::collections::HashMap;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::UNIX_EPOCH;

use lumen_db::Database;
use lumen_model::{RepoExtensionEntry, RepoIndex};
use serde::Deserialize;
use sha2::{Digest, Sha256};
use url::Url;

use crate::types::{AppUpdateInfo, HubError, HubExtensionCatalog};

/// Cached `(file_size, modified_ms, sha256_hex)` keyed by APK path so repeated
/// `/v1/app/update` checks avoid re-hashing a 50+ MB APK on every app launch.
pub type ApkHashCache = Arc<Mutex<HashMap<PathBuf, (u64, i64, String)>>>;

#[derive(Deserialize)]
struct UpdateSidecar {
    version_name: Option<String>,
    version_code: Option<u32>,
    #[serde(default)]
    abis: HashMap<String, UpdateAbiEntry>,
}

#[derive(Deserialize)]
struct UpdateAbiEntry {
    filename: Option<String>,
    version_code: Option<u32>,
}

pub fn is_safe_ext_id(ext_id: &str) -> bool {
    !ext_id.is_empty()
        && ext_id.len() <= 80
        && ext_id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

pub fn is_valid_abi(abi: &str) -> bool {
    matches!(abi, "arm64-v8a" | "x86_64" | "armeabi-v7a")
}

/// Resolves the PC's local extension catalog (from `repo` table `file://` URLs,
/// `hub_repo_dir` setting, or workspace `dist/repo/index.json` near the binary).
/// Each extension keeps its original `sha256` and Ed25519 `signature` intact so
/// the phone verifies authenticity against `public_key`.
pub fn resolve_hub_extensions(db_path: &Path) -> Option<HubExtensionCatalog> {
    let index_path = find_local_repo_index(db_path)?;
    let raw = std::fs::read(&index_path).ok()?;
    let index: RepoIndex = serde_json::from_slice(&raw).ok()?;
    let extensions = index
        .extensions
        .into_iter()
        .map(|mut e| {
            e.url_wasm = format!("hub-wasm://{}", e.id);
            e
        })
        .collect::<Vec<RepoExtensionEntry>>();

    Some(HubExtensionCatalog {
        repo_name: index.name,
        public_key: index.public_key,
        extensions,
    })
}

/// Reads the signed `.wasm` bytes for `ext_id` from the PC's local extension repo.
pub fn read_hub_extension_wasm(db_path: &Path, ext_id: &str) -> Result<Vec<u8>, HubError> {
    if !is_safe_ext_id(ext_id) {
        return Err(HubError::Message("ID ekstensi tidak valid".to_string()));
    }
    let index_path = find_local_repo_index(db_path).ok_or_else(|| {
        HubError::Message("repo ekstensi lokal di PC tidak ditemukan".to_string())
    })?;
    let raw = std::fs::read(&index_path)?;
    let index: RepoIndex = serde_json::from_slice(&raw)?;
    let entry = index
        .extensions
        .into_iter()
        .find(|e| e.id == ext_id)
        .ok_or_else(|| HubError::Message(format!("ekstensi '{ext_id}' tidak ada di PC Hub")))?;

    if let Ok(parsed) = Url::parse(&entry.url_wasm) {
        if parsed.scheme() == "file" {
            if let Ok(p) = parsed.to_file_path() {
                if p.exists() {
                    return Ok(std::fs::read(p)?);
                }
            }
        }
    }
    if let Some(repo_dir) = index_path.parent() {
        let sibling = repo_dir.join(format!("{ext_id}.wasm"));
        if sibling.exists() {
            return Ok(std::fs::read(sibling)?);
        }
    }
    Err(HubError::Message(format!(
        "berkas WASM untuk '{ext_id}' tidak ditemukan di PC"
    )))
}

/// Locates the newest Android release APK on the PC matching `abi` and returns
/// its update metadata (version, size, modified time, and SHA-256).
pub fn resolve_android_update(
    db_path: &Path,
    abi: &str,
    cache: &ApkHashCache,
) -> Option<AppUpdateInfo> {
    if !is_valid_abi(abi) {
        return None;
    }
    let apk_path = resolve_android_apk_path(db_path, abi)?;
    let meta = std::fs::metadata(&apk_path).ok()?;
    let size_bytes = meta.len();
    let modified_ms = meta
        .modified()
        .ok()
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0);
    let filename = apk_path.file_name()?.to_str()?.to_string();

    let sidecar = apk_path
        .parent()
        .and_then(|dir| std::fs::read(dir.join("android-update.json")).ok())
        .and_then(|b| serde_json::from_slice::<UpdateSidecar>(&b).ok());

    let version_name = sidecar
        .as_ref()
        .and_then(|s| s.version_name.clone())
        .filter(|s| !s.trim().is_empty())
        .or_else(|| parse_version_from_apk_name(&filename))
        .unwrap_or_else(|| env!("CARGO_PKG_VERSION").to_string());

    let version_code = sidecar
        .as_ref()
        .and_then(|s| {
            s.abis
                .get(abi)
                .and_then(|a| a.version_code)
                .or(s.version_code)
        })
        .unwrap_or(0);

    let sha256 = cached_file_sha256(&apk_path, size_bytes, modified_ms, cache).ok()?;

    Some(AppUpdateInfo {
        version_name,
        version_code,
        abi: abi.to_string(),
        filename,
        sha256,
        size_bytes,
        modified_ms,
    })
}

/// Resolves the concrete `.apk` file path on PC for `abi`.
pub fn resolve_android_apk_path(db_path: &Path, abi: &str) -> Option<PathBuf> {
    if !is_valid_abi(abi) {
        return None;
    }
    let release_dir = find_release_dir(db_path)?;

    if let Ok(raw) = std::fs::read(release_dir.join("android-update.json")) {
        if let Ok(sidecar) = serde_json::from_slice::<UpdateSidecar>(&raw) {
            if let Some(fname) = sidecar.abis.get(abi).and_then(|a| a.filename.as_deref()) {
                let candidate = release_dir.join(Path::new(fname).file_name()?);
                if candidate.is_file() {
                    return Some(candidate);
                }
            }
        }
    }

    let suffix_lumen = format!("-android-{abi}.apk");
    let exact_flutter = format!("app-{abi}-release.apk");
    let mut best: Option<(i64, PathBuf)> = None;
    let entries = std::fs::read_dir(&release_dir).ok()?;
    for entry in entries.flatten() {
        let path = entry.path();
        if !path.is_file() {
            continue;
        }
        let Some(name) = path.file_name().and_then(|n| n.to_str()) else {
            continue;
        };
        let lower = name.to_ascii_lowercase();
        let matches = (lower.starts_with("lumen-") && lower.ends_with(&suffix_lumen))
            || lower == exact_flutter;
        if !matches {
            continue;
        }
        let mtime = entry
            .metadata()
            .ok()
            .and_then(|m| m.modified().ok())
            .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
            .map(|d| d.as_millis() as i64)
            .unwrap_or(0);
        if best.as_ref().is_none_or(|(prev, _)| mtime >= *prev) {
            best = Some((mtime, path));
        }
    }
    best.map(|(_, p)| p)
}

fn find_local_repo_index(db_path: &Path) -> Option<PathBuf> {
    if let Ok(db) = Database::open(db_path) {
        if let Ok(Some(custom_dir)) = query_setting(&db, "hub_repo_dir") {
            let p = PathBuf::from(&custom_dir);
            let idx = if p.is_file() { p } else { p.join("index.json") };
            if idx.is_file() {
                return Some(idx);
            }
        }
        if let Ok(mut stmt) = db
            .connection()
            .prepare("SELECT url FROM repo ORDER BY name")
        {
            if let Ok(rows) = stmt.query_map([], |r| r.get::<_, String>(0)) {
                for url in rows.flatten() {
                    if let Ok(parsed) = Url::parse(&url) {
                        if parsed.scheme() == "file" {
                            if let Ok(p) = parsed.to_file_path() {
                                if p.is_file() {
                                    return Some(p);
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    find_workspace_dist_dir()?
        .join("repo")
        .join("index.json")
        .tap_file()
}

fn find_release_dir(db_path: &Path) -> Option<PathBuf> {
    if let Ok(db) = Database::open(db_path) {
        if let Ok(Some(custom_dir)) = query_setting(&db, "hub_release_dir") {
            let p = PathBuf::from(custom_dir);
            if p.is_dir() {
                return Some(p);
            }
        }
    }
    if let Some(repo_idx) = find_local_repo_index(db_path) {
        if let Some(repo_dir) = repo_idx.parent() {
            if let Some(dist_dir) = repo_dir.parent() {
                if dist_dir.is_dir() {
                    return Some(dist_dir.to_path_buf());
                }
            }
        }
    }
    find_workspace_dist_dir()
}

fn find_workspace_dist_dir() -> Option<PathBuf> {
    let candidates = [
        std::env::current_exe()
            .ok()
            .and_then(|p| p.parent().map(Path::to_path_buf)),
        std::env::current_dir().ok(),
    ];
    for start in candidates.into_iter().flatten() {
        let mut cur = Some(start.as_path());
        for _ in 0..10 {
            let Some(dir) = cur else { break };
            let dist = dir.join("dist");
            if dist.is_dir() {
                return Some(dist);
            }
            if dir.join("repo").join("index.json").is_file()
                || dir.join("android-update.json").is_file()
            {
                return Some(dir.to_path_buf());
            }
            cur = dir.parent();
        }
    }
    None
}

fn query_setting(db: &Database, key: &str) -> Result<Option<String>, rusqlite::Error> {
    use rusqlite::OptionalExtension;
    db.connection()
        .query_row(
            "SELECT value_json FROM setting WHERE key = ?1",
            [key],
            |r| r.get::<_, String>(0),
        )
        .optional()
        .map(|opt| {
            opt.map(|raw| serde_json::from_str::<String>(&raw).unwrap_or(raw))
                .filter(|s| !s.trim().is_empty())
        })
}

fn parse_version_from_apk_name(filename: &str) -> Option<String> {
    let rest = filename
        .strip_prefix("Lumen-")
        .or_else(|| filename.strip_prefix("lumen-"))?;
    let (ver, _) = rest.split_once("-android-")?;
    let trimmed = ver.trim();
    (!trimmed.is_empty()).then(|| trimmed.to_string())
}

fn cached_file_sha256(
    path: &Path,
    size: u64,
    mtime_ms: i64,
    cache: &ApkHashCache,
) -> std::io::Result<String> {
    if let Ok(guard) = cache.lock() {
        if let Some((c_size, c_mtime, c_hash)) = guard.get(path) {
            if *c_size == size && *c_mtime == mtime_ms {
                return Ok(c_hash.clone());
            }
        }
    }
    let mut file = std::fs::File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buf = [0u8; 65_536];
    loop {
        let n = file.read(&mut buf)?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
    }
    let digest = hex::encode(hasher.finalize());
    if let Ok(mut guard) = cache.lock() {
        guard.insert(path.to_path_buf(), (size, mtime_ms, digest.clone()));
    }
    Ok(digest)
}

trait PathExt {
    fn tap_file(self) -> Option<PathBuf>;
}
impl PathExt for PathBuf {
    fn tap_file(self) -> Option<PathBuf> {
        self.is_file().then_some(self)
    }
}
