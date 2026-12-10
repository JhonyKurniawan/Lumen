pub mod js_sandbox;
pub mod runtime;
pub mod signature;

use lumen_model::ExtensionError;
use thiserror::Error;

pub const SUPPORTED_ABI_VERSION: u32 = 1;

#[derive(Debug, Error)]
pub enum HostError {
    #[error("ekstensi memerlukan versi aplikasi lebih baru (ABI ditemukan: {found}, didukung: {supported})")]
    UnsupportedAbiVersion { found: u32, supported: u32 },
    #[error("checksum WASM tidak cocok (diharapkan {expected}, ditemukan {actual})")]
    ChecksumMismatch { expected: String, actual: String },
    #[error("tanda tangan ekstensi ditolak: {0}")]
    InvalidSignature(String),
    #[error("gagal kompilasi modul WASM: {0}")]
    WasmCompile(String),
    #[error("ekspor wajib WASM tidak ditemukan: {0}")]
    MissingExport(&'static str),
    #[error("eksekusi ekstensi dihentikan karena melewati batas instruksi (fuel)")]
    FuelExhausted,
    #[error("eksekusi ekstensi melebihi batas waktu")]
    Timeout,
    #[error("kesalahan runtime WASM: {0}")]
    WasmRuntime(String),
    #[error("kesalahan evaluasi JS: {0}")]
    JsEval(String),
    #[error("kesalahan serialisasi: {0}")]
    Serialization(String),
    #[error("ekstensi mengembalikan error ({:?}): {}", .0.kind, .0.message)]
    Extension(ExtensionError),
}

pub use js_sandbox::eval_sandboxed;
pub use runtime::{CompiledExtension, SandboxLimits};
pub use signature::{sha256_hex, sign_sha256_hex, verify_wasm_signature};

#[cfg(test)]
mod tests {
    use super::*;
    use ed25519_dalek::SigningKey;
    use lumen_net::NetClient;
    use rand::rngs::OsRng;
    use std::collections::HashMap;
    use std::sync::{Arc, Mutex};
    use std::time::Duration;

    #[test]
    fn stops_infinite_loop_by_fuel() {
        let wasm = wat::parse_str(
            r#"(module
                (memory (export "memory") 1)
                (func (export "lumen_abi_version") (result i32) i32.const 1)
                (func (export "lumen_alloc") (param i32) (result i32) i32.const 1024)
                (func (export "lumen_dealloc") (param i32 i32))
                (func (export "lumen_call") (param i32 i32 i32 i32) (result i64)
                    (loop $l (br $l))
                    i64.const 0
                )
            )"#,
        )
        .expect("parse wat");

        let ext = CompiledExtension::compile(&wasm).expect("compile");
        let net = NetClient::new().expect("net");
        let limits = SandboxLimits {
            max_fuel: 50_000,
            timeout: Duration::from_secs(5),
            ..SandboxLimits::default()
        };

        let err = ext
            .call_raw(
                "home",
                "{}",
                "evil",
                &net,
                HashMap::new(),
                Arc::new(Mutex::new(HashMap::new())),
                Arc::new(Mutex::new(Vec::new())),
                &limits,
            )
            .expect_err("infinite loop must fail");
        assert!(matches!(err, HostError::FuelExhausted), "got: {err:?}");
    }

    #[test]
    fn stops_infinite_loop_by_timeout() {
        let wasm = wat::parse_str(
            r#"(module
                (memory (export "memory") 1)
                (func (export "lumen_abi_version") (result i32) i32.const 1)
                (func (export "lumen_alloc") (param i32) (result i32) i32.const 1024)
                (func (export "lumen_dealloc") (param i32 i32))
                (func (export "lumen_call") (param i32 i32 i32 i32) (result i64)
                    (loop $l (br $l))
                    i64.const 0
                )
            )"#,
        )
        .expect("parse wat");

        let ext = CompiledExtension::compile(&wasm).expect("compile");
        let net = NetClient::new().expect("net");
        let limits = SandboxLimits {
            max_fuel: 200_000_000,
            timeout: Duration::from_millis(60),
            ..SandboxLimits::default()
        };

        let err = ext
            .call_raw(
                "home",
                "{}",
                "slow",
                &net,
                HashMap::new(),
                Arc::new(Mutex::new(HashMap::new())),
                Arc::new(Mutex::new(Vec::new())),
                &limits,
            )
            .expect_err("slow loop must time out");
        assert!(matches!(err, HostError::Timeout), "got: {err:?}");
    }

    #[test]
    fn rejects_invalid_signature_and_tampered_wasm() {
        let mut csprng = OsRng;
        let signing_key = SigningKey::generate(&mut csprng);
        let other_key = SigningKey::generate(&mut csprng);
        let pub_hex = hex::encode(signing_key.verifying_key().to_bytes());

        let wasm = b"\0asm\x01\0\0\0";
        let sha = sha256_hex(wasm);
        let valid_sig = sign_sha256_hex(&signing_key, &sha);
        let wrong_sig = sign_sha256_hex(&other_key, &sha);

        verify_wasm_signature(wasm, &sha, &valid_sig, &pub_hex).expect("valid signature");

        let err = verify_wasm_signature(wasm, &sha, &wrong_sig, &pub_hex)
            .expect_err("wrong signature must be rejected");
        assert!(matches!(err, HostError::InvalidSignature(_)));

        let tampered = b"\0asm\x01\0\0\x01";
        let err = verify_wasm_signature(tampered, &sha, &valid_sig, &pub_hex)
            .expect_err("tampered bytes must be rejected");
        assert!(matches!(err, HostError::ChecksumMismatch { .. }));
    }

    #[test]
    fn flags_foreign_abi_version() {
        let wasm = wat::parse_str(
            r#"(module
                (memory (export "memory") 1)
                (func (export "lumen_abi_version") (result i32) i32.const 99)
            )"#,
        )
        .expect("parse wat");

        let err = CompiledExtension::compile(&wasm)
            .err()
            .expect("foreign abi must be flagged");
        assert!(matches!(
            err,
            HostError::UnsupportedAbiVersion {
                found: 99,
                supported: 1
            }
        ));
    }

    #[test]
    fn evaluates_packed_js_and_stops_infinite_js_loop() {
        let packed = r#"(function(p,a,c,k,e,d){while(c--)if(k[c])p=p.replace(new RegExp('\\b'+c.toString(a)+'\\b','g'),k[c]);return p}('0://1.2/3.4',5,5,'https|cdn|example|video|m3u8'.split('|'),0,{}))"#;
        let out = eval_sandboxed(packed, "", Duration::from_secs(2)).expect("unpack");
        assert_eq!(out, "https://cdn.example/video.m3u8");

        let err = eval_sandboxed("while(true){}", "", Duration::from_millis(80))
            .expect_err("infinite js loop must time out");
        assert!(matches!(err, HostError::Timeout | HostError::JsEval(_)));
    }

    #[test]
    #[ignore = "live network smoke test for dist/repo/bilibili.wasm"]
    fn live_bilibili_wasm_smoke() {
        use std::collections::{BTreeMap, HashMap};
        use std::path::PathBuf;
        use std::sync::{Arc, Mutex};

        let wasm_path =
            PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../dist/repo/bilibili.wasm");
        let bytes = std::fs::read(&wasm_path).expect("read bilibili.wasm");
        let compiled = CompiledExtension::compile(&bytes).expect("compile");
        let net = lumen_net::NetClient::new().expect("net");
        let kv = Arc::new(Mutex::new(HashMap::new()));
        let logs = Arc::new(Mutex::new(Vec::new()));
        let limits = SandboxLimits::default();

        let manifest: lumen_model::ExtensionManifest = compiled
            .call_json(
                "manifest",
                &serde_json::json!({}),
                "bilibili",
                &net,
                HashMap::new(),
                kv.clone(),
                logs.clone(),
                &limits,
            )
            .expect("manifest");
        assert_eq!(manifest.id, "bilibili");
        assert_eq!(manifest.kinds, vec![lumen_model::MediaKind::Video]);
        assert!(manifest.capabilities.filters);
        assert!(manifest.icon_url.is_some());

        let defs: Vec<lumen_model::FilterDef> = compiled
            .call_json(
                "filters",
                &serde_json::json!({}),
                "bilibili",
                &net,
                HashMap::new(),
                kv.clone(),
                logs.clone(),
                &limits,
            )
            .expect("filters");
        assert!(defs.len() >= 3);

        let pop: lumen_model::Page<lumen_model::MediaRef> = compiled
            .call_json(
                "popular",
                &lumen_model::PageInput { page: 1 },
                "bilibili",
                &net,
                HashMap::new(),
                kv.clone(),
                logs.clone(),
                &limits,
            )
            .expect("popular");
        assert!(!pop.items.is_empty(), "popular must return videos");

        let latest: lumen_model::Page<lumen_model::MediaRef> = compiled
            .call_json(
                "latest",
                &lumen_model::PageInput { page: 1 },
                "bilibili",
                &net,
                HashMap::new(),
                kv.clone(),
                logs.clone(),
                &limits,
            )
            .expect("latest");
        assert!(!latest.items.is_empty(), "latest must return videos");

        let filtered_empty: lumen_model::Page<lumen_model::MediaRef> = compiled
            .call_json(
                "search",
                &lumen_model::SearchInput {
                    query: String::new(),
                    filters: BTreeMap::from([
                        ("category".to_string(), "gaming".to_string()),
                        ("duration".to_string(), "2".to_string()),
                    ]),
                    page: 1,
                },
                "bilibili",
                &net,
                HashMap::new(),
                kv.clone(),
                logs.clone(),
                &limits,
            )
            .expect("filtered empty query search");
        assert!(
            !filtered_empty.items.is_empty(),
            "empty-query filtered search must return videos"
        );

        let first = &pop.items[0];
        let details: lumen_model::MediaDetails = compiled
            .call_json(
                "details",
                &lumen_model::IdInput {
                    id: first.id.clone(),
                },
                "bilibili",
                &net,
                HashMap::new(),
                kv.clone(),
                logs.clone(),
                &limits,
            )
            .expect("details");
        assert!(!details.reference.title.is_empty());

        let sources: Vec<lumen_model::VideoSource> = compiled
            .call_json(
                "videos",
                &lumen_model::IdInput {
                    id: first.id.clone(),
                },
                "bilibili",
                &net,
                HashMap::new(),
                kv.clone(),
                logs.clone(),
                &limits,
            )
            .expect("videos");
        assert!(!sources.is_empty(), "videos must return playable streams");
        assert!(
            sources[0]
                .headers
                .iter()
                .any(|(k, v)| k == "X-Lumen-Audio-Url" && !v.is_empty()),
            "bilibili DASH video must include X-Lumen-Audio-Url header"
        );

        let related: Vec<lumen_model::MediaRef> = compiled
            .call_json(
                "related",
                &lumen_model::IdInput {
                    id: first.id.clone(),
                },
                "bilibili",
                &net,
                HashMap::new(),
                kv,
                logs,
                &limits,
            )
            .expect("related");
        assert!(!related.is_empty(), "related must return videos");
        println!(
            "LIVE BILIBILI OK: pop={}, latest={}, filtered={}, sources={} (top={:?}), related={}",
            pop.items.len(),
            latest.items.len(),
            filtered_empty.items.len(),
            sources.len(),
            sources[0].quality,
            related.len(),
        );
    }
}
