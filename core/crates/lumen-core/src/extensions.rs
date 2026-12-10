use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

use lumen_db::Database;
use lumen_ext_host::{
    verify_wasm_signature, CompiledExtension, HostError, SandboxLimits, SUPPORTED_ABI_VERSION,
};
use lumen_model::{
    ExtensionErrorKind, ExtensionHealthStatus, ExtensionManifest, MediaKind, RepoExtensionEntry,
    RepoIndex,
};
use lumen_net::{NetClient, NetError};
use serde::{Deserialize, Serialize};
use thiserror::Error;
use url::Url;

const PARSE_FAILURE_THRESHOLD: u32 = 3;

type KvStore = Arc<Mutex<HashMap<String, String>>>;

#[derive(Debug, Error)]
pub enum CoreError {
    #[error("kesalahan database: {0}")]
    Db(#[from] lumen_db::DbError),
    #[error("kesalahan SQLite: {0}")]
    Sqlite(#[from] rusqlite::Error),
    #[error("kesalahan jaringan: {0}")]
    Net(#[from] NetError),
    #[error("kesalahan runtime ekstensi: {0}")]
    Host(#[from] HostError),
    #[error("kesalahan IO: {0}")]
    Io(#[from] std::io::Error),
    #[error("kesalahan JSON: {0}")]
    Json(#[from] serde_json::Error),
    #[error("{0}")]
    Message(String),
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RepoRecord {
    pub url: String,
    pub name: String,
    pub public_key: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct InstalledExtension {
    pub id: String,
    pub name: String,
    pub version: String,
    pub kinds: Vec<MediaKind>,
    pub abi_version: u32,
    pub enabled: bool,
    pub repo_url: Option<String>,
    pub sha256: String,
    pub icon_url: Option<String>,
    pub settings: HashMap<String, String>,
    pub health: ExtensionHealthStatus,
}

pub struct ExtensionManager {
    app_dir: PathBuf,
    db_path: PathBuf,
    net: NetClient,
    compiled_cache: Mutex<HashMap<String, Arc<CompiledExtension>>>,
    kv_stores: Mutex<HashMap<String, KvStore>>,
    parse_failures: Mutex<HashMap<String, u32>>,
    sandbox: SandboxLimits,
}

impl ExtensionManager {
    pub fn new(app_dir: impl AsRef<Path>) -> Result<Self, CoreError> {
        let app_dir = app_dir.as_ref().to_path_buf();
        std::fs::create_dir_all(app_dir.join("extensions"))?;
        let db_path = app_dir.join("lumen.db");
        let _ = Database::open(&db_path)?;
        let net = NetClient::new()?;
        Ok(Self {
            app_dir,
            db_path,
            net,
            compiled_cache: Mutex::new(HashMap::new()),
            kv_stores: Mutex::new(HashMap::new()),
            parse_failures: Mutex::new(HashMap::new()),
            sandbox: SandboxLimits::default(),
        })
    }

    pub fn net(&self) -> &NetClient {
        &self.net
    }

    pub fn add_repo(&self, repo_url: &str) -> Result<RepoRecord, CoreError> {
        let index = self.fetch_repo_index(repo_url)?;
        let db = Database::open(&self.db_path)?;

        let existing_key: Option<String> = db
            .connection()
            .query_row(
                "SELECT public_key FROM repo WHERE url = ?1",
                [repo_url],
                |row| row.get(0),
            )
            .ok();

        if let Some(stored) = existing_key {
            if !stored.eq_ignore_ascii_case(index.public_key.trim()) {
                return Err(CoreError::Message(
                    "kunci publik repo berubah dari kunci yang tersimpan (TOFU ditolak)"
                        .to_string(),
                ));
            }
            db.connection().execute(
                "UPDATE repo SET name = ?1 WHERE url = ?2",
                rusqlite::params![index.name, repo_url],
            )?;
        } else {
            db.connection().execute(
                "INSERT INTO repo (url, name, public_key) VALUES (?1, ?2, ?3)",
                rusqlite::params![repo_url, index.name, index.public_key],
            )?;
        }

        Ok(RepoRecord {
            url: repo_url.to_string(),
            name: index.name,
            public_key: index.public_key,
        })
    }

    pub fn list_repos(&self) -> Result<Vec<RepoRecord>, CoreError> {
        let db = Database::open(&self.db_path)?;
        let mut stmt = db
            .connection()
            .prepare("SELECT url, name, public_key FROM repo ORDER BY name")?;
        let rows = stmt
            .query_map([], |row| {
                Ok(RepoRecord {
                    url: row.get(0)?,
                    name: row.get(1)?,
                    public_key: row.get(2)?,
                })
            })?
            .collect::<Result<Vec<_>, _>>()?;
        Ok(rows)
    }

    pub fn list_available(&self) -> Result<Vec<(String, RepoExtensionEntry)>, CoreError> {
        let repos = self.list_repos()?;
        let mut out = Vec::new();
        for repo in repos {
            if let Ok(index) = self.fetch_repo_index(&repo.url) {
                for entry in index.extensions {
                    out.push((repo.url.clone(), entry));
                }
            }
        }
        Ok(out)
    }

    pub fn install_or_update(&self, ext_id: &str) -> Result<InstalledExtension, CoreError> {
        let repos = self.list_repos()?;
        let mut found: Option<(RepoRecord, RepoExtensionEntry)> = None;
        for repo in repos {
            let index = self.fetch_repo_index(&repo.url)?;
            if let Some(entry) = index.extensions.into_iter().find(|e| e.id == ext_id) {
                found = Some((repo, entry));
                break;
            }
        }

        let (repo, entry) = found.ok_or_else(|| {
            CoreError::Message(format!(
                "ekstensi '{ext_id}' tidak ditemukan di repo mana pun"
            ))
        })?;

        let wasm_bytes = self.fetch_resource_bytes(&entry.url_wasm)?;
        self.install_from_bytes(&repo.url, &repo.public_key, entry, &wasm_bytes)
    }

    /// Verifies `wasm_bytes` against `entry.sha256`, `entry.signature`, and `public_key`,
    /// compiles the WASM module, persists it, and upserts the SQLite `extension` row.
    pub fn install_from_bytes(
        &self,
        repo_url: &str,
        public_key: &str,
        entry: RepoExtensionEntry,
        wasm_bytes: &[u8],
    ) -> Result<InstalledExtension, CoreError> {
        verify_wasm_signature(wasm_bytes, &entry.sha256, &entry.signature, public_key)?;

        let compiled = CompiledExtension::compile(wasm_bytes)?;
        let manifest: ExtensionManifest = compiled.call_json(
            "manifest",
            &serde_json::json!({}),
            &entry.id,
            &self.net,
            HashMap::new(),
            Arc::new(Mutex::new(HashMap::new())),
            Arc::new(Mutex::new(Vec::new())),
            &self.sandbox,
        )?;

        let wasm_path = self.wasm_path(&entry.id);
        std::fs::write(&wasm_path, wasm_bytes)?;

        let db = Database::open(&self.db_path)?;
        let prev_settings: Option<String> = db
            .connection()
            .query_row(
                "SELECT settings_json FROM extension WHERE id = ?1",
                [&entry.id],
                |row| row.get(0),
            )
            .ok();
        let settings_json = prev_settings.unwrap_or_else(|| {
            let mut defaults = HashMap::new();
            for s in &manifest.settings {
                defaults.insert(s.key.clone(), s.default_value.clone());
            }
            serde_json::to_string(&defaults).unwrap_or_else(|_| "{}".to_string())
        });
        let kinds_json = serde_json::to_string(&manifest.kinds)?;
        let icon_url = manifest.icon_url.or(entry.icon_url);

        db.connection().execute(
            "INSERT INTO extension (id, name, version, kinds_json, abi_version, enabled, repo_url, sha256, settings_json, icon_url)
             VALUES (?1, ?2, ?3, ?4, ?5, 1, ?6, ?7, ?8, ?9)
             ON CONFLICT(id) DO UPDATE SET
               name = excluded.name,
               version = excluded.version,
               kinds_json = excluded.kinds_json,
               abi_version = excluded.abi_version,
               repo_url = excluded.repo_url,
               sha256 = excluded.sha256,
               icon_url = excluded.icon_url",
            rusqlite::params![
                manifest.id,
                manifest.name,
                manifest.version,
                kinds_json,
                compiled.abi_version() as i64,
                repo_url,
                entry.sha256,
                settings_json,
                icon_url,
            ],
        )?;

        if let Ok(mut cache) = self.compiled_cache.lock() {
            cache.insert(entry.id.clone(), Arc::new(compiled));
        }
        if let Ok(mut failures) = self.parse_failures.lock() {
            failures.remove(&entry.id);
        }

        self.get_installed(&entry.id)?
            .ok_or_else(|| CoreError::Message("gagal membaca ulang ekstensi terpasang".to_string()))
    }

    pub fn uninstall(&self, ext_id: &str) -> Result<(), CoreError> {
        let db = Database::open(&self.db_path)?;
        db.connection()
            .execute("DELETE FROM extension WHERE id = ?1", [ext_id])?;
        let path = self.wasm_path(ext_id);
        if path.exists() {
            std::fs::remove_file(path)?;
        }
        if let Ok(mut cache) = self.compiled_cache.lock() {
            cache.remove(ext_id);
        }
        Ok(())
    }

    pub fn set_enabled(&self, ext_id: &str, enabled: bool) -> Result<(), CoreError> {
        let db = Database::open(&self.db_path)?;
        db.connection().execute(
            "UPDATE extension SET enabled = ?1 WHERE id = ?2",
            rusqlite::params![if enabled { 1 } else { 0 }, ext_id],
        )?;
        Ok(())
    }

    pub fn set_setting(&self, ext_id: &str, key: &str, value: &str) -> Result<(), CoreError> {
        let db = Database::open(&self.db_path)?;
        let raw: String = db.connection().query_row(
            "SELECT settings_json FROM extension WHERE id = ?1",
            [ext_id],
            |row| row.get(0),
        )?;
        let mut map: HashMap<String, String> = serde_json::from_str(&raw).unwrap_or_default();
        map.insert(key.to_string(), value.to_string());
        let updated = serde_json::to_string(&map)?;
        db.connection().execute(
            "UPDATE extension SET settings_json = ?1 WHERE id = ?2",
            rusqlite::params![updated, ext_id],
        )?;
        Ok(())
    }

    pub fn list_installed(&self) -> Result<Vec<InstalledExtension>, CoreError> {
        let db = Database::open(&self.db_path)?;
        let mut stmt = db.connection().prepare(
            "SELECT id, name, version, kinds_json, abi_version, enabled, repo_url, sha256, settings_json, icon_url
             FROM extension ORDER BY name",
        )?;
        let rows = stmt
            .query_map([], |row| {
                let id: String = row.get(0)?;
                let kinds_json: String = row.get(3)?;
                let abi_version: i64 = row.get(4)?;
                let enabled: i64 = row.get(5)?;
                let settings_json: String = row.get(8)?;
                let icon_url: Option<String> = row.get(9)?;
                Ok((
                    id,
                    row.get::<_, String>(1)?,
                    row.get::<_, String>(2)?,
                    kinds_json,
                    abi_version as u32,
                    enabled != 0,
                    row.get::<_, Option<String>>(6)?,
                    row.get::<_, String>(7)?,
                    settings_json,
                    icon_url,
                ))
            })?
            .collect::<Result<Vec<_>, _>>()?;

        let mut list = Vec::with_capacity(rows.len());
        for (
            id,
            name,
            version,
            kinds_json,
            abi_version,
            enabled,
            repo_url,
            sha256,
            settings_json,
            icon_url,
        ) in rows
        {
            let kinds: Vec<MediaKind> = serde_json::from_str(&kinds_json).unwrap_or_default();
            let settings: HashMap<String, String> =
                serde_json::from_str(&settings_json).unwrap_or_default();
            let health = self.compute_health(&id, abi_version);
            list.push(InstalledExtension {
                id,
                name,
                version,
                kinds,
                abi_version,
                enabled,
                repo_url,
                sha256,
                icon_url,
                settings,
                health,
            });
        }
        Ok(list)
    }

    pub fn get_installed(&self, ext_id: &str) -> Result<Option<InstalledExtension>, CoreError> {
        Ok(self
            .list_installed()?
            .into_iter()
            .find(|ext| ext.id == ext_id))
    }

    pub fn call_extension<I: Serialize, O: for<'de> Deserialize<'de>>(
        &self,
        ext_id: &str,
        method: &str,
        input: &I,
    ) -> Result<O, CoreError> {
        let info = self
            .get_installed(ext_id)?
            .ok_or_else(|| CoreError::Message(format!("ekstensi '{ext_id}' belum terpasang")))?;
        if !info.enabled {
            return Err(CoreError::Message(format!(
                "ekstensi '{ext_id}' sedang dinonaktifkan"
            )));
        }
        let compiled = self.load_compiled(ext_id)?;
        let kv = self.kv_for(ext_id);
        let logs = Arc::new(Mutex::new(Vec::new()));

        let res = compiled.call_json(
            method,
            input,
            ext_id,
            &self.net,
            info.settings,
            kv,
            logs,
            &self.sandbox,
        );
        self.record_call_health(ext_id, &res);
        res.map_err(CoreError::from)
    }

    pub fn record_parse_failure_for_test(&self, ext_id: &str) {
        if let Ok(mut map) = self.parse_failures.lock() {
            *map.entry(ext_id.to_string()).or_insert(0) += 1;
        }
    }

    fn record_call_health<O>(&self, ext_id: &str, res: &Result<O, HostError>) {
        let Ok(mut map) = self.parse_failures.lock() else {
            return;
        };
        match res {
            Ok(_) => {
                map.remove(ext_id);
            }
            Err(HostError::Extension(e)) if e.kind == ExtensionErrorKind::Parse => {
                *map.entry(ext_id.to_string()).or_insert(0) += 1;
            }
            Err(_) => {}
        }
    }

    fn compute_health(&self, ext_id: &str, abi_version: u32) -> ExtensionHealthStatus {
        if abi_version != SUPPORTED_ABI_VERSION {
            return ExtensionHealthStatus::NeedsAppUpdate;
        }
        let count = self
            .parse_failures
            .lock()
            .ok()
            .and_then(|m| m.get(ext_id).copied())
            .unwrap_or(0);
        if count >= PARSE_FAILURE_THRESHOLD {
            ExtensionHealthStatus::Degraded
        } else {
            ExtensionHealthStatus::Healthy
        }
    }

    fn load_compiled(&self, ext_id: &str) -> Result<Arc<CompiledExtension>, CoreError> {
        if let Ok(cache) = self.compiled_cache.lock() {
            if let Some(ext) = cache.get(ext_id) {
                return Ok(Arc::clone(ext));
            }
        }
        let bytes = std::fs::read(self.wasm_path(ext_id))?;
        let compiled = Arc::new(CompiledExtension::compile(&bytes)?);
        if let Ok(mut cache) = self.compiled_cache.lock() {
            cache.insert(ext_id.to_string(), Arc::clone(&compiled));
        }
        Ok(compiled)
    }

    fn kv_for(&self, ext_id: &str) -> KvStore {
        if let Ok(mut map) = self.kv_stores.lock() {
            return Arc::clone(
                map.entry(ext_id.to_string())
                    .or_insert_with(|| Arc::new(Mutex::new(HashMap::new()))),
            );
        }
        Arc::new(Mutex::new(HashMap::new()))
    }

    fn wasm_path(&self, ext_id: &str) -> PathBuf {
        self.app_dir
            .join("extensions")
            .join(format!("{ext_id}.wasm"))
    }

    fn fetch_repo_index(&self, repo_url: &str) -> Result<RepoIndex, CoreError> {
        let raw = self.fetch_resource_bytes(repo_url)?;
        Ok(serde_json::from_slice(&raw)?)
    }

    fn fetch_resource_bytes(&self, url: &str) -> Result<Vec<u8>, CoreError> {
        if let Ok(parsed) = Url::parse(url) {
            if parsed.scheme() == "file" {
                let path = parsed
                    .to_file_path()
                    .map_err(|_| CoreError::Message(format!("path file:// tidak valid: {url}")))?;
                return Ok(std::fs::read(path)?);
            }
        }
        Ok(self.net.fetch_bytes(url)?)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use ed25519_dalek::SigningKey;
    use lumen_ext_host::{sha256_hex, sign_sha256_hex};
    use rand::rngs::OsRng;
    use tempfile::TempDir;

    #[test]
    fn repo_tofu_rejects_bad_signature_and_tracks_degraded_health() {
        let tmp = TempDir::new().expect("temp dir");
        let repo_dir = tmp.path().join("repo");
        std::fs::create_dir_all(&repo_dir).expect("mkdir repo");

        let mut rng = OsRng;
        let key = SigningKey::generate(&mut rng);
        let pub_hex = hex::encode(key.verifying_key().to_bytes());

        // Minimal valid ABI v1 WASM returning a static manifest JSON.
        let manifest_json = r#"{"ok":{"id":"demo","name":"Demo","version":"0.1.0","lang":"id","kinds":["anime"],"capabilities":{},"default_base_url":"https://example.test","settings":[{"key":"base_url","label":"Base URL","description":null,"default_value":"https://example.test","kind":"url"}]}}"#;
        let len = manifest_json.len();
        let wat_src = format!(
            r#"(module
                (memory (export "memory") 1)
                (data (i32.const 4096) "{escaped}")
                (func (export "lumen_abi_version") (result i32) i32.const 1)
                (func (export "lumen_alloc") (param i32) (result i32) i32.const 1024)
                (func (export "lumen_dealloc") (param i32 i32))
                (func (export "lumen_call") (param i32 i32 i32 i32) (result i64)
                    i64.const {packed}
                )
            )"#,
            escaped = manifest_json.replace('"', "\\\""),
            packed = (4096u64 << 32) | (len as u64)
        );
        let wasm_bytes = wat::parse_str(&wat_src).expect("wat");
        let wasm_path = repo_dir.join("demo.wasm");
        std::fs::write(&wasm_path, &wasm_bytes).expect("write wasm");

        let sha = sha256_hex(&wasm_bytes);
        let valid_sig = sign_sha256_hex(&key, &sha);
        let wasm_url = Url::from_file_path(&wasm_path)
            .expect("wasm url")
            .to_string();

        let index = RepoIndex {
            name: "Repo Lokal".to_string(),
            public_key: pub_hex,
            extensions: vec![RepoExtensionEntry {
                id: "demo".to_string(),
                name: "Demo".to_string(),
                version: "0.1.0".to_string(),
                abi_version: 1,
                kinds: vec![MediaKind::Anime],
                icon_url: Some("https://example.test/icon.png".to_string()),
                url_wasm: wasm_url.clone(),
                sha256: sha.clone(),
                signature: valid_sig,
            }],
        };
        let index_path = repo_dir.join("index.json");
        std::fs::write(
            &index_path,
            serde_json::to_string_pretty(&index).expect("json"),
        )
        .expect("write index");
        let index_url = Url::from_file_path(&index_path)
            .expect("index url")
            .to_string();

        let mgr = ExtensionManager::new(tmp.path().join("app")).expect("mgr");
        let rec = mgr.add_repo(&index_url).expect("add repo");
        assert_eq!(rec.name, "Repo Lokal");

        let installed = mgr.install_or_update("demo").expect("install demo");
        assert_eq!(installed.id, "demo");
        assert_eq!(installed.health, ExtensionHealthStatus::Healthy);

        mgr.set_setting("demo", "base_url", "https://mirror.example.test")
            .expect("set setting");
        let updated = mgr.get_installed("demo").expect("get").expect("some");
        assert_eq!(
            updated.settings.get("base_url").map(String::as_str),
            Some("https://mirror.example.test")
        );

        for _ in 0..3 {
            mgr.record_parse_failure_for_test("demo");
        }
        let degraded = mgr.get_installed("demo").expect("get").expect("some");
        assert_eq!(degraded.health, ExtensionHealthStatus::Degraded);

        mgr.set_enabled("demo", false).expect("disable");
        assert!(
            !mgr.get_installed("demo")
                .expect("get")
                .expect("some")
                .enabled
        );
        mgr.uninstall("demo").expect("uninstall");
        assert!(mgr.get_installed("demo").expect("get").is_none());
    }
}
