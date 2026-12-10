use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

use lumen_model::LoginInfo;
use lumen_net::NetClient;
use sha2::{Digest, Sha256};

/// Session state held strictly in memory (never written to SQLite).
/// Passwords are never accepted, stored, or logged anywhere in Lumen.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SessionState {
    None,
    Active,
    Expired,
}

impl SessionState {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::None => "none",
            Self::Active => "active",
            Self::Expired => "expired",
        }
    }
}

#[derive(Debug, Clone)]
pub struct AccountExtensionInfo {
    pub id: String,
    pub name: String,
    pub supports_login: bool,
    pub supports_account_history: bool,
    pub supports_push_progress: bool,
    pub session_status: String,
    pub login_info: Option<LoginInfo>,
}

#[derive(Default)]
pub struct SessionTracker {
    states: Mutex<HashMap<String, SessionState>>,
}

impl SessionTracker {
    pub fn set_session(
        &self,
        net: &NetClient,
        ext_id: &str,
        domain_url: &str,
        raw_cookies: &str,
    ) -> Result<usize, String> {
        let pairs = parse_cookies(raw_cookies);
        if pairs.is_empty() {
            return Err("tidak ada cookie sesi valid yang diberikan".to_string());
        }
        net.clear_session_cookies(ext_id)
            .map_err(|e| e.to_string())?;
        net.set_session_cookies(ext_id, domain_url, &pairs)
            .map_err(|e| e.to_string())?;
        if let Ok(mut guard) = self.states.lock() {
            guard.insert(ext_id.to_string(), SessionState::Active);
        }
        Ok(pairs.len())
    }

    pub fn clear_session(&self, net: &NetClient, ext_id: &str) -> Result<(), String> {
        net.clear_session_cookies(ext_id)
            .map_err(|e| e.to_string())?;
        if let Ok(mut guard) = self.states.lock() {
            guard.remove(ext_id);
        }
        Ok(())
    }

    pub fn mark_expired(&self, ext_id: &str) {
        if let Ok(mut guard) = self.states.lock() {
            guard.insert(ext_id.to_string(), SessionState::Expired);
        }
    }

    pub fn status(&self, ext_id: &str) -> SessionState {
        self.states
            .lock()
            .ok()
            .and_then(|g| g.get(ext_id).copied())
            .unwrap_or(SessionState::None)
    }
}

/// Parses cookies from either:
/// - JSON map: `{"sid":"abc","csrf":"xyz"}`
/// - JSON array: `[{"name":"sid","value":"abc"}]`
/// - Standard HTTP Cookie header: `sid=abc; csrf=xyz`
pub fn parse_cookies(raw: &str) -> Vec<(String, String)> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Vec::new();
    }
    if let Ok(map) = serde_json::from_str::<HashMap<String, String>>(trimmed) {
        return map
            .into_iter()
            .filter(|(k, v)| !k.trim().is_empty() && !v.trim().is_empty())
            .map(|(k, v)| (k.trim().to_string(), v.trim().to_string()))
            .collect();
    }
    if let Ok(arr) = serde_json::from_str::<Vec<serde_json::Value>>(trimmed) {
        let mut out = Vec::new();
        for item in arr {
            let name = item
                .get("name")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .trim();
            let value = item
                .get("value")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .trim();
            if !name.is_empty() && !value.is_empty() {
                out.push((name.to_string(), value.to_string()));
            }
        }
        if !out.is_empty() {
            return out;
        }
    }
    trimmed
        .split(';')
        .filter_map(|part| {
            let (k, v) = part.split_once('=')?;
            let key = k.trim();
            let val = v.trim();
            if key.is_empty() || val.is_empty() {
                None
            } else {
                Some((key.to_string(), val.to_string()))
            }
        })
        .collect()
}

fn secret_path(app_dir: &Path, key: &str) -> PathBuf {
    let mut hasher = Sha256::new();
    hasher.update(key.as_bytes());
    let name = hex::encode(hasher.finalize());
    app_dir.join("secure").join(format!("{name}.bin"))
}

/// Encrypts and writes a secret (session cookie or hub token) using Windows DPAPI
/// (`CryptProtectData`, current-user scope). On Android, secrets are stored in
/// `AndroidKeyStore` via Kotlin `KeystoreSecureStore` instead.
#[cfg(target_os = "windows")]
pub fn desktop_secure_write(app_dir: &Path, key: &str, value: &str) -> Result<(), String> {
    let encrypted = dpapi_protect(value.as_bytes())?;
    let path = secret_path(app_dir, key);
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    std::fs::write(path, encrypted).map_err(|e| e.to_string())
}

#[cfg(target_os = "windows")]
pub fn desktop_secure_read(app_dir: &Path, key: &str) -> Result<Option<String>, String> {
    let path = secret_path(app_dir, key);
    if !path.exists() {
        return Ok(None);
    }
    let encrypted = std::fs::read(path).map_err(|e| e.to_string())?;
    let plain = dpapi_unprotect(&encrypted)?;
    String::from_utf8(plain)
        .map(Some)
        .map_err(|_| "data terenkripsi bukan UTF-8 valid".to_string())
}

#[cfg(not(target_os = "windows"))]
pub fn desktop_secure_write(_app_dir: &Path, _key: &str, _value: &str) -> Result<(), String> {
    Err("gunakan AndroidKeyStore di platform Android".to_string())
}

#[cfg(not(target_os = "windows"))]
pub fn desktop_secure_read(_app_dir: &Path, _key: &str) -> Result<Option<String>, String> {
    Ok(None)
}

pub fn desktop_secure_delete(app_dir: &Path, key: &str) -> Result<(), String> {
    let path = secret_path(app_dir, key);
    if path.exists() {
        std::fs::remove_file(path).map_err(|e| e.to_string())?;
    }
    Ok(())
}

#[cfg(target_os = "windows")]
#[repr(C)]
struct DataBlob {
    cb_data: u32,
    pb_data: *mut u8,
}

#[cfg(target_os = "windows")]
#[link(name = "crypt32")]
extern "system" {
    fn CryptProtectData(
        p_data_in: *const DataBlob,
        sz_data_descr: *const u16,
        p_optional_entropy: *const DataBlob,
        pv_reserved: *mut core::ffi::c_void,
        p_prompt_struct: *mut core::ffi::c_void,
        dw_flags: u32,
        p_data_out: *mut DataBlob,
    ) -> i32;

    fn CryptUnprotectData(
        p_data_in: *const DataBlob,
        ppsz_data_descr: *mut *mut u16,
        p_optional_entropy: *const DataBlob,
        pv_reserved: *mut core::ffi::c_void,
        p_prompt_struct: *mut core::ffi::c_void,
        dw_flags: u32,
        p_data_out: *mut DataBlob,
    ) -> i32;
}

#[cfg(target_os = "windows")]
#[link(name = "kernel32")]
extern "system" {
    fn LocalFree(h_mem: *mut core::ffi::c_void) -> *mut core::ffi::c_void;
}

#[cfg(target_os = "windows")]
const CRYPTPROTECT_UI_FORBIDDEN: u32 = 0x01;

#[cfg(target_os = "windows")]
fn dpapi_protect(plain: &[u8]) -> Result<Vec<u8>, String> {
    let mut copy = plain.to_vec();
    let input = DataBlob {
        cb_data: u32::try_from(copy.len()).map_err(|_| "data terlalu besar".to_string())?,
        pb_data: copy.as_mut_ptr(),
    };
    let mut output = DataBlob {
        cb_data: 0,
        pb_data: std::ptr::null_mut(),
    };
    let ok = unsafe {
        CryptProtectData(
            &input,
            std::ptr::null(),
            std::ptr::null(),
            std::ptr::null_mut(),
            std::ptr::null_mut(),
            CRYPTPROTECT_UI_FORBIDDEN,
            &mut output,
        )
    };
    if ok == 0 || output.pb_data.is_null() {
        return Err("enkripsi DPAPI gagal".to_string());
    }
    let slice = unsafe { std::slice::from_raw_parts(output.pb_data, output.cb_data as usize) };
    let res = slice.to_vec();
    unsafe {
        LocalFree(output.pb_data.cast());
    }
    Ok(res)
}

#[cfg(target_os = "windows")]
fn dpapi_unprotect(cipher: &[u8]) -> Result<Vec<u8>, String> {
    let mut copy = cipher.to_vec();
    let input = DataBlob {
        cb_data: u32::try_from(copy.len()).map_err(|_| "data terlalu besar".to_string())?,
        pb_data: copy.as_mut_ptr(),
    };
    let mut output = DataBlob {
        cb_data: 0,
        pb_data: std::ptr::null_mut(),
    };
    let ok = unsafe {
        CryptUnprotectData(
            &input,
            std::ptr::null_mut(),
            std::ptr::null(),
            std::ptr::null_mut(),
            std::ptr::null_mut(),
            CRYPTPROTECT_UI_FORBIDDEN,
            &mut output,
        )
    };
    if ok == 0 || output.pb_data.is_null() {
        return Err("dekripsi DPAPI gagal".to_string());
    }
    let slice = unsafe { std::slice::from_raw_parts(output.pb_data, output.cb_data as usize) };
    let res = slice.to_vec();
    unsafe {
        LocalFree(output.pb_data.cast());
    }
    Ok(res)
}

#[cfg(test)]
mod tests {
    use std::io::{Read, Write};
    use std::net::TcpListener;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::Arc;
    use std::time::Duration;

    use lumen_model::HttpRequest;
    use tempfile::TempDir;

    use super::*;

    fn start_auth_test_server(expected_cookie: &'static str) -> (String, Arc<AtomicBool>) {
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind");
        let port = listener.local_addr().expect("addr").port();
        listener.set_nonblocking(true).expect("nb");
        let stop = Arc::new(AtomicBool::new(false));
        let stop_bg = Arc::clone(&stop);
        std::thread::spawn(move || {
            while !stop_bg.load(Ordering::SeqCst) {
                match listener.accept() {
                    Ok((mut s, _)) => {
                        let _ = s.set_nonblocking(false);
                        let mut buf = [0u8; 2048];
                        let n = s.read(&mut buf).unwrap_or(0);
                        let req = String::from_utf8_lossy(&buf[..n]);
                        let authed = req.lines().any(|l| {
                            l.to_ascii_lowercase().starts_with("cookie:")
                                && l.contains(expected_cookie)
                        });
                        if authed {
                            let body = r#"{"items":[{"title":"Frieren (Akun)","episode":7}]}"#;
                            let resp = format!(
                                "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                                body.len()
                            );
                            let _ = s.write_all(resp.as_bytes());
                        } else {
                            let _ = s.write_all(
                                b"HTTP/1.1 401 Unauthorized\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
                            );
                        }
                    }
                    Err(ref e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                        std::thread::sleep(Duration::from_millis(10));
                    }
                    Err(_) => break,
                }
            }
        });
        (format!("http://127.0.0.1:{port}"), stop)
    }

    #[test]
    fn cookie_session_persists_across_restart_encrypted_and_never_touches_sqlite() {
        let tmp = TempDir::new().expect("tmp");
        let db_path = tmp.path().join("lumen.db");
        let _ = lumen_db::Database::open(&db_path).expect("db");

        let (base_url, stop) = start_auth_test_server("lumen_sid=tok_live_987654");
        let raw_cookie = "lumen_sid=tok_live_987654; theme=pastel";

        // 1. Unauthenticated request returns 401.
        let net1 = NetClient::new().expect("net1");
        let tracker1 = SessionTracker::default();
        assert_eq!(tracker1.status("demo-auth"), SessionState::None);
        let unauth = net1
            .fetch_for_extension(
                "demo-auth",
                &HttpRequest {
                    method: "GET".into(),
                    url: format!("{base_url}/account/history"),
                    headers: vec![],
                    body: None,
                },
            )
            .expect("req");
        assert_eq!(unauth.status, 401);

        // 2. Save cookie in memory + encrypted OS store (DPAPI on Windows).
        let n = tracker1
            .set_session(&net1, "demo-auth", &base_url, raw_cookie)
            .expect("set session");
        assert_eq!(n, 2);
        assert_eq!(tracker1.status("demo-auth"), SessionState::Active);

        let authed = net1
            .fetch_for_extension(
                "demo-auth",
                &HttpRequest {
                    method: "GET".into(),
                    url: format!("{base_url}/account/history"),
                    headers: vec![],
                    body: None,
                },
            )
            .expect("authed req");
        assert_eq!(authed.status, 200);
        assert!(authed.body.contains("Frieren (Akun)"));

        #[cfg(target_os = "windows")]
        {
            desktop_secure_write(tmp.path(), "session:demo-auth", raw_cookie).expect("dpapi write");
            // On-disk secure file MUST be encrypted (raw cookie MUST NOT appear in ciphertext!).
            let sp = secret_path(tmp.path(), "session:demo-auth");
            let cipher = std::fs::read(&sp).expect("cipher");
            assert!(
                !String::from_utf8_lossy(&cipher).contains("tok_live_987654"),
                "ciphertext must not contain plaintext cookie"
            );

            // 3. Simulated app restart: brand new NetClient + SessionTracker restore session!
            let restored = desktop_secure_read(tmp.path(), "session:demo-auth")
                .expect("dpapi read")
                .expect("cookie present");
            let net2 = NetClient::new().expect("net2");
            let tracker2 = SessionTracker::default();
            tracker2
                .set_session(&net2, "demo-auth", &base_url, &restored)
                .expect("restore");
            let after_restart = net2
                .fetch_for_extension(
                    "demo-auth",
                    &HttpRequest {
                        method: "GET".into(),
                        url: format!("{base_url}/account/history"),
                        headers: vec![],
                        body: None,
                    },
                )
                .expect("req after restart");
            assert_eq!(after_restart.status, 200);

            // 4. Expired session flips status to `expired`.
            tracker2.mark_expired("demo-auth");
            assert_eq!(tracker2.status("demo-auth"), SessionState::Expired);

            // 5. Clearing deletes encrypted secret & clears cookie jar.
            tracker2.clear_session(&net2, "demo-auth").expect("clear");
            desktop_secure_delete(tmp.path(), "session:demo-auth").expect("del");
            assert!(desktop_secure_read(tmp.path(), "session:demo-auth")
                .expect("gone")
                .is_none());
        }

        // 6. SQLite lumen.db MUST NOT contain any session token or local history leak!
        let db_bytes = std::fs::read(&db_path).expect("read db");
        assert!(!String::from_utf8_lossy(&db_bytes).contains("tok_live_987654"));
        let local_hist =
            crate::library::local_history(&db_path, lumen_model::MediaKind::Anime, 1).expect("h");
        assert!(local_hist.is_empty());

        stop.store(true, Ordering::SeqCst);
    }
}
