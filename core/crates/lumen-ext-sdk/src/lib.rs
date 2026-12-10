pub mod host;
pub mod html;

pub use base64;
pub use lumen_model;
pub use regex;
pub use scraper;
pub use serde;
pub use serde_json;
pub use urlencoding;

use lumen_model::{
    AccountHistoryItem, Episode, ExtensionEnvelope, ExtensionError, ExtensionErrorKind,
    ExtensionManifest, FilterDef, HomeSection, IdInput, LoginInfo, MediaDetails, MediaRef, Page,
    PageInput, PushProgressInput, ScheduleDay, SearchInput, VideoSource,
};
use serde::Serialize;

pub const ABI_VERSION: u32 = 1;

pub type ExtResult<T> = Result<T, ExtensionError>;

pub trait Extension: Default {
    fn manifest(&self) -> ExtensionManifest;
    fn home(&self, page: u32) -> ExtResult<Vec<HomeSection>>;
    fn popular(&self, page: u32) -> ExtResult<Page<MediaRef>>;
    fn latest(&self, page: u32) -> ExtResult<Page<MediaRef>>;
    fn search(&self, input: SearchInput) -> ExtResult<Page<MediaRef>>;
    fn details(&self, id: &str) -> ExtResult<MediaDetails>;
    fn episodes(&self, id: &str) -> ExtResult<Vec<Episode>>;
    fn videos(&self, episode_id: &str) -> ExtResult<Vec<VideoSource>>;

    fn filters(&self) -> ExtResult<Vec<FilterDef>> {
        Ok(Vec::new())
    }

    fn related(&self, _id: &str) -> ExtResult<Vec<MediaRef>> {
        Ok(Vec::new())
    }

    fn schedule(&self) -> ExtResult<Vec<ScheduleDay>> {
        Ok(Vec::new())
    }

    fn login_info(&self) -> ExtResult<Option<LoginInfo>> {
        Ok(None)
    }

    fn account_history(&self, _page: u32) -> ExtResult<Page<AccountHistoryItem>> {
        Err(ExtensionError::new(
            ExtensionErrorKind::Unsupported,
            "ekstensi ini tidak mendukung history akun",
        ))
    }

    fn push_progress(&self, _input: PushProgressInput) -> ExtResult<()> {
        Err(ExtensionError::new(
            ExtensionErrorKind::Unsupported,
            "ekstensi ini tidak mendukung kirim progress",
        ))
    }
}

pub fn dispatch_call<E: Extension>(ext: &E, method: &str, input_json: &str) -> String {
    match method {
        "manifest" => encode_result(Ok(ext.manifest())),
        "home" => {
            let page = serde_json::from_str::<PageInput>(input_json)
                .map(|p| p.page.max(1))
                .unwrap_or(1);
            encode_result(ext.home(page))
        }
        "popular" => {
            let page = serde_json::from_str::<PageInput>(input_json)
                .map(|p| p.page.max(1))
                .unwrap_or(1);
            encode_result(ext.popular(page))
        }
        "latest" => {
            let page = serde_json::from_str::<PageInput>(input_json)
                .map(|p| p.page.max(1))
                .unwrap_or(1);
            encode_result(ext.latest(page))
        }
        "search" => match serde_json::from_str::<SearchInput>(input_json) {
            Ok(mut input) => {
                input.page = input.page.max(1);
                encode_result(ext.search(input))
            }
            Err(e) => encode_result::<Page<MediaRef>>(Err(ExtensionError::new(
                ExtensionErrorKind::Parse,
                format!("input search tidak valid: {e}"),
            ))),
        },
        "filters" => encode_result(ext.filters()),
        "details" => match parse_id_input(input_json) {
            Ok(id) => encode_result(ext.details(&id)),
            Err(e) => encode_result::<MediaDetails>(Err(e)),
        },
        "episodes" => match parse_id_input(input_json) {
            Ok(id) => encode_result(ext.episodes(&id)),
            Err(e) => encode_result::<Vec<Episode>>(Err(e)),
        },
        "videos" => match parse_id_input(input_json) {
            Ok(id) => encode_result(ext.videos(&id)),
            Err(e) => encode_result::<Vec<VideoSource>>(Err(e)),
        },
        "related" => match parse_id_input(input_json) {
            Ok(id) => encode_result(ext.related(&id)),
            Err(e) => encode_result::<Vec<MediaRef>>(Err(e)),
        },
        "schedule" => encode_result(ext.schedule()),
        "login_info" => encode_result(ext.login_info()),
        "account_history" => {
            let page = serde_json::from_str::<PageInput>(input_json)
                .map(|p| p.page.max(1))
                .unwrap_or(1);
            encode_result(ext.account_history(page))
        }
        "push_progress" => match serde_json::from_str::<PushProgressInput>(input_json) {
            Ok(input) => encode_result(ext.push_progress(input)),
            Err(e) => encode_result::<()>(Err(ExtensionError::new(
                ExtensionErrorKind::Parse,
                format!("input push_progress tidak valid: {e}"),
            ))),
        },
        other => encode_result::<()>(Err(ExtensionError::new(
            ExtensionErrorKind::Unsupported,
            format!("method '{other}' tidak dikenal"),
        ))),
    }
}

fn parse_id_input(input_json: &str) -> ExtResult<String> {
    if let Ok(input) = serde_json::from_str::<IdInput>(input_json) {
        return Ok(input.id);
    }
    serde_json::from_str::<String>(input_json).map_err(|e| {
        ExtensionError::new(
            ExtensionErrorKind::Parse,
            format!("input id tidak valid: {e}"),
        )
    })
}

fn encode_result<T: Serialize>(res: ExtResult<T>) -> String {
    let env = match res {
        Ok(val) => ExtensionEnvelope::success(val),
        Err(err) => ExtensionEnvelope::failure(err),
    };
    serde_json::to_string(&env).unwrap_or_else(|_| {
        r#"{"error":{"kind":"parse","message":"gagal serialisasi hasil ekstensi"}}"#.to_string()
    })
}

#[doc(hidden)]
pub fn alloc_buffer(len: u32) -> u32 {
    let mut buf = Vec::<u8>::with_capacity(len as usize);
    let ptr = buf.as_mut_ptr();
    std::mem::forget(buf);
    ptr as u32
}

#[doc(hidden)]
pub fn dealloc_buffer(ptr: u32, len: u32) {
    if ptr == 0 {
        return;
    }
    unsafe {
        let _ = Vec::from_raw_parts(ptr as *mut u8, 0, len as usize);
    }
}

#[doc(hidden)]
pub fn call_exported<E: Extension>(
    method_ptr: u32,
    method_len: u32,
    input_ptr: u32,
    input_len: u32,
) -> u64 {
    let method = unsafe {
        let slice = std::slice::from_raw_parts(method_ptr as *const u8, method_len as usize);
        std::str::from_utf8(slice).unwrap_or("")
    };
    let input = unsafe {
        let slice = std::slice::from_raw_parts(input_ptr as *const u8, input_len as usize);
        std::str::from_utf8(slice).unwrap_or("{}")
    };

    let ext = E::default();
    let out = dispatch_call(&ext, method, input);
    let mut bytes = out.into_bytes();
    bytes.shrink_to_fit();
    let ptr = bytes.as_mut_ptr() as u32;
    let len = bytes.len() as u32;
    std::mem::forget(bytes);
    ((ptr as u64) << 32) | (len as u64)
}

#[macro_export]
macro_rules! lumen_extension {
    ($ext_ty:ty) => {
        #[no_mangle]
        pub extern "C" fn lumen_abi_version() -> u32 {
            $crate::ABI_VERSION
        }

        #[no_mangle]
        pub extern "C" fn lumen_alloc(len: u32) -> u32 {
            $crate::alloc_buffer(len)
        }

        #[no_mangle]
        pub extern "C" fn lumen_dealloc(ptr: u32, len: u32) {
            $crate::dealloc_buffer(ptr, len)
        }

        #[no_mangle]
        pub extern "C" fn lumen_call(
            method_ptr: u32,
            method_len: u32,
            input_ptr: u32,
            input_len: u32,
        ) -> u64 {
            $crate::call_exported::<$ext_ty>(method_ptr, method_len, input_ptr, input_len)
        }
    };
}
