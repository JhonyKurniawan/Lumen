use lumen_model::{ExtensionError, ExtensionErrorKind, HttpRequest, HttpResponse};
use serde::{Deserialize, Serialize};

#[derive(Deserialize)]
struct HostJsonResult<T> {
    ok: Option<T>,
    error: Option<String>,
}

#[derive(Serialize)]
struct JsEvalReq<'a> {
    code: &'a str,
    input: &'a str,
}

#[derive(Serialize)]
struct KvSetReq<'a> {
    key: &'a str,
    value: &'a str,
}

pub fn http_fetch(req: &HttpRequest) -> Result<HttpResponse, ExtensionError> {
    let payload = serde_json::to_string(req)
        .map_err(|e| ExtensionError::new(ExtensionErrorKind::Network, e.to_string()))?;
    let raw = raw_http_fetch(&payload);
    parse_host_result(&raw, ExtensionErrorKind::Network)
}

pub fn http_get(url: &str, headers: Vec<(String, String)>) -> Result<HttpResponse, ExtensionError> {
    http_fetch(&HttpRequest {
        method: "GET".to_string(),
        url: url.to_string(),
        headers,
        body: None,
    })
}

pub fn http_post_form(
    url: &str,
    form: &[(&str, &str)],
    mut headers: Vec<(String, String)>,
) -> Result<HttpResponse, ExtensionError> {
    let encoded = form
        .iter()
        .map(|(k, v)| format!("{}={}", urlencoding::encode(k), urlencoding::encode(v)))
        .collect::<Vec<_>>()
        .join("&");
    headers.push((
        "Content-Type".to_string(),
        "application/x-www-form-urlencoded; charset=UTF-8".to_string(),
    ));
    http_fetch(&HttpRequest {
        method: "POST".to_string(),
        url: url.to_string(),
        headers,
        body: Some(encoded),
    })
}

pub fn js_eval(code: &str, input: &str) -> Result<String, ExtensionError> {
    let payload = serde_json::to_string(&JsEvalReq { code, input })
        .map_err(|e| ExtensionError::new(ExtensionErrorKind::Parse, e.to_string()))?;
    let raw = raw_js_eval(&payload);
    parse_host_result(&raw, ExtensionErrorKind::Parse)
}

pub fn kv_get(key: &str) -> Option<String> {
    let raw = raw_kv_get(key);
    parse_host_result::<Option<String>>(&raw, ExtensionErrorKind::Parse)
        .ok()
        .flatten()
}

pub fn kv_set(key: &str, value: &str) {
    if let Ok(payload) = serde_json::to_string(&KvSetReq { key, value }) {
        let _ = raw_kv_set(&payload);
    }
}

pub fn setting_get(key: &str) -> Option<String> {
    let raw = raw_setting_get(key);
    parse_host_result::<Option<String>>(&raw, ExtensionErrorKind::Parse)
        .ok()
        .flatten()
}

pub fn log_info(msg: &str) {
    raw_log(1, msg);
}

pub fn log_warn(msg: &str) {
    raw_log(2, msg);
}

pub fn now_ms() -> i64 {
    raw_now_ms()
}

fn parse_host_result<T: for<'de> Deserialize<'de>>(
    raw: &str,
    err_kind: ExtensionErrorKind,
) -> Result<T, ExtensionError> {
    let parsed: HostJsonResult<T> = serde_json::from_str(raw)
        .map_err(|e| ExtensionError::new(err_kind, format!("respons host tidak valid: {e}")))?;
    if let Some(err) = parsed.error {
        return Err(ExtensionError::new(err_kind, err));
    }
    parsed
        .ok
        .ok_or_else(|| ExtensionError::new(err_kind, "respons host kosong"))
}

#[cfg(target_arch = "wasm32")]
mod wasm_imports {
    #[link(wasm_import_module = "lumen")]
    extern "C" {
        pub fn http_fetch(ptr: u32, len: u32) -> u64;
        pub fn js_eval(ptr: u32, len: u32) -> u64;
        pub fn kv_get(ptr: u32, len: u32) -> u64;
        pub fn kv_set(ptr: u32, len: u32) -> u64;
        pub fn setting_get(ptr: u32, len: u32) -> u64;
        pub fn log(level: u32, ptr: u32, len: u32);
        pub fn now_ms() -> i64;
    }

    pub fn take_packed_string(packed: u64) -> String {
        let ptr = (packed >> 32) as usize;
        let len = (packed & 0xFFFF_FFFF) as usize;
        if ptr == 0 || len == 0 {
            return String::new();
        }
        unsafe {
            let bytes = Vec::from_raw_parts(ptr as *mut u8, len, len);
            String::from_utf8(bytes).unwrap_or_default()
        }
    }
}

#[cfg(target_arch = "wasm32")]
fn raw_http_fetch(payload: &str) -> String {
    let b = payload.as_bytes();
    wasm_imports::take_packed_string(unsafe {
        wasm_imports::http_fetch(b.as_ptr() as u32, b.len() as u32)
    })
}

#[cfg(target_arch = "wasm32")]
fn raw_js_eval(payload: &str) -> String {
    let b = payload.as_bytes();
    wasm_imports::take_packed_string(unsafe {
        wasm_imports::js_eval(b.as_ptr() as u32, b.len() as u32)
    })
}

#[cfg(target_arch = "wasm32")]
fn raw_kv_get(key: &str) -> String {
    let b = key.as_bytes();
    wasm_imports::take_packed_string(unsafe {
        wasm_imports::kv_get(b.as_ptr() as u32, b.len() as u32)
    })
}

#[cfg(target_arch = "wasm32")]
fn raw_kv_set(payload: &str) -> String {
    let b = payload.as_bytes();
    wasm_imports::take_packed_string(unsafe {
        wasm_imports::kv_set(b.as_ptr() as u32, b.len() as u32)
    })
}

#[cfg(target_arch = "wasm32")]
fn raw_setting_get(key: &str) -> String {
    let b = key.as_bytes();
    wasm_imports::take_packed_string(unsafe {
        wasm_imports::setting_get(b.as_ptr() as u32, b.len() as u32)
    })
}

#[cfg(target_arch = "wasm32")]
fn raw_log(level: u32, msg: &str) {
    let b = msg.as_bytes();
    unsafe {
        wasm_imports::log(level, b.as_ptr() as u32, b.len() as u32);
    }
}

#[cfg(target_arch = "wasm32")]
fn raw_now_ms() -> i64 {
    unsafe { wasm_imports::now_ms() }
}

#[cfg(not(target_arch = "wasm32"))]
pub mod mock {
    use std::cell::RefCell;
    use std::collections::HashMap;

    use lumen_model::{HttpRequest, HttpResponse};

    pub trait NativeHostBridge {
        fn http_fetch(&self, req: &HttpRequest) -> Result<HttpResponse, String>;
        fn js_eval(&self, code: &str, input: &str) -> Result<String, String>;
        fn setting_get(&self, key: &str) -> Option<String> {
            let _ = key;
            None
        }
    }

    thread_local! {
        static BRIDGE: RefCell<Option<Box<dyn NativeHostBridge>>> = RefCell::new(None);
        static KV: RefCell<HashMap<String, String>> = RefCell::new(HashMap::new());
    }

    pub fn with_host<R>(bridge: impl NativeHostBridge + 'static, f: impl FnOnce() -> R) -> R {
        BRIDGE.with(|cell| {
            *cell.borrow_mut() = Some(Box::new(bridge));
        });
        KV.with(|kv| kv.borrow_mut().clear());
        let res = f();
        BRIDGE.with(|cell| {
            *cell.borrow_mut() = None;
        });
        res
    }

    pub(crate) fn call_http(payload: &str) -> String {
        let req: HttpRequest = match serde_json::from_str(payload) {
            Ok(r) => r,
            Err(e) => return serde_json::json!({ "error": e.to_string() }).to_string(),
        };
        BRIDGE.with(|cell| match cell.borrow().as_ref() {
            Some(bridge) => match bridge.http_fetch(&req) {
                Ok(resp) => serde_json::json!({ "ok": resp }).to_string(),
                Err(e) => serde_json::json!({ "error": e }).to_string(),
            },
            None => serde_json::json!({ "error": "mock host belum dipasang" }).to_string(),
        })
    }

    pub(crate) fn call_js(payload: &str) -> String {
        let v: serde_json::Value = match serde_json::from_str(payload) {
            Ok(v) => v,
            Err(e) => return serde_json::json!({ "error": e.to_string() }).to_string(),
        };
        let code = v.get("code").and_then(|x| x.as_str()).unwrap_or("");
        let input = v.get("input").and_then(|x| x.as_str()).unwrap_or("");
        BRIDGE.with(|cell| match cell.borrow().as_ref() {
            Some(bridge) => match bridge.js_eval(code, input) {
                Ok(out) => serde_json::json!({ "ok": out }).to_string(),
                Err(e) => serde_json::json!({ "error": e }).to_string(),
            },
            None => serde_json::json!({ "error": "mock host belum dipasang" }).to_string(),
        })
    }

    pub(crate) fn call_kv_get(key: &str) -> String {
        let val = KV.with(|kv| kv.borrow().get(key).cloned());
        serde_json::json!({ "ok": val }).to_string()
    }

    pub(crate) fn call_kv_set(payload: &str) -> String {
        if let Ok(v) = serde_json::from_str::<serde_json::Value>(payload) {
            if let (Some(k), Some(val)) = (
                v.get("key").and_then(|x| x.as_str()),
                v.get("value").and_then(|x| x.as_str()),
            ) {
                KV.with(|kv| {
                    kv.borrow_mut().insert(k.to_string(), val.to_string());
                });
            }
        }
        serde_json::json!({ "ok": true }).to_string()
    }

    pub(crate) fn call_setting_get(key: &str) -> String {
        let val = BRIDGE.with(|cell| cell.borrow().as_ref().and_then(|b| b.setting_get(key)));
        serde_json::json!({ "ok": val }).to_string()
    }
}

#[cfg(not(target_arch = "wasm32"))]
fn raw_http_fetch(payload: &str) -> String {
    mock::call_http(payload)
}

#[cfg(not(target_arch = "wasm32"))]
fn raw_js_eval(payload: &str) -> String {
    mock::call_js(payload)
}

#[cfg(not(target_arch = "wasm32"))]
fn raw_kv_get(key: &str) -> String {
    mock::call_kv_get(key)
}

#[cfg(not(target_arch = "wasm32"))]
fn raw_kv_set(payload: &str) -> String {
    mock::call_kv_set(payload)
}

#[cfg(not(target_arch = "wasm32"))]
fn raw_setting_get(key: &str) -> String {
    mock::call_setting_get(key)
}

#[cfg(not(target_arch = "wasm32"))]
fn raw_log(_level: u32, _msg: &str) {}

#[cfg(not(target_arch = "wasm32"))]
fn raw_now_ms() -> i64 {
    0
}
