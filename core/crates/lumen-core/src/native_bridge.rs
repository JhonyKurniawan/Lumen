//! C ABI hooks exported from `lumen_core.dll` for the native Windows runner (`app/windows/runner`)
//! to register the Microsoft Edge WebView2 session delegate and query active DoH proxy settings.

use std::ffi::{c_char, CStr, CString};
use std::sync::Arc;

use lumen_model::{HttpRequest, HttpResponse};

pub type CWebViewFetchCallback =
    unsafe extern "C" fn(req_json_utf8: *const c_char, out_resp_json: *mut *mut c_char) -> i32;
pub type CFreeStringCallback = unsafe extern "C" fn(ptr: *mut c_char);

/// Registers the Windows Edge WebView2 fetch delegate into `lumen-net`.
///
/// # Safety
/// `fetch_cb` and `free_cb` must remain valid for the lifetime of the process, and
/// `free_cb` must free any non-null string written to `out_resp_json` by `fetch_cb`.
#[no_mangle]
pub unsafe extern "C" fn lumen_register_native_webview_fetcher(
    fetch_cb: CWebViewFetchCallback,
    free_cb: CFreeStringCallback,
) {
    lumen_net::register_native_webview_fetcher(Arc::new(move |req: &HttpRequest| {
        let json = serde_json::to_string(req).ok()?;
        let c_req = CString::new(json).ok()?;
        let mut out_ptr: *mut c_char = std::ptr::null_mut();
        let ok = unsafe { fetch_cb(c_req.as_ptr(), &mut out_ptr) };
        if ok == 0 || out_ptr.is_null() {
            if !out_ptr.is_null() {
                unsafe { free_cb(out_ptr) };
            }
            return None;
        }
        let parsed = unsafe { CStr::from_ptr(out_ptr) }
            .to_str()
            .ok()
            .and_then(|s| serde_json::from_str::<HttpResponse>(s).ok());
        unsafe { free_cb(out_ptr) };
        parsed
    }));
}

/// Writes the active local DoH loopback proxy URL (e.g. `http://127.0.0.1:54321`) into `out_buf`
/// as a NUL-terminated UTF-8 string and returns its length, or `0` if system DNS is active.
///
/// # Safety
/// `out_buf` must point to a writable buffer of at least `buf_len` bytes.
#[no_mangle]
pub unsafe extern "C" fn lumen_get_active_doh_proxy_url(
    out_buf: *mut c_char,
    buf_len: usize,
) -> usize {
    if out_buf.is_null() || buf_len < 2 {
        return 0;
    }
    let Some(url) = crate::api::active_doh_proxy_url() else {
        unsafe { *out_buf = 0 };
        return 0;
    };
    let bytes = url.as_bytes();
    if bytes.len() + 1 > buf_len {
        unsafe { *out_buf = 0 };
        return 0;
    }
    unsafe {
        std::ptr::copy_nonoverlapping(bytes.as_ptr(), out_buf.cast::<u8>(), bytes.len());
        *out_buf.add(bytes.len()) = 0;
    }
    bytes.len()
}
