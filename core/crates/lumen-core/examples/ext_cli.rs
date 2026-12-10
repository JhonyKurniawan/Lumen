use std::collections::{BTreeMap, HashMap};
use std::path::PathBuf;
use std::sync::{Arc, Mutex};

use lumen_ext_host::{CompiledExtension, SandboxLimits};
use lumen_model::{
    Episode, ExtensionManifest, FilterDef, HomeSection, IdInput, MediaDetails, MediaRef, Page,
    PageInput, ScheduleDay, SearchInput, VideoSource,
};
use lumen_net::NetClient;

fn main() {
    if let Err(err) = run() {
        eprintln!("ext_cli error: {err}");
        std::process::exit(1);
    }
}

fn run() -> Result<(), String> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args.len() < 2 {
        return Err(
            "Penggunaan:\n  ext_cli search <ext_id> <query>\n  ext_cli filters <ext_id>\n  ext_cli filter <ext_id> <k=v...> [--page N] [--query Q]\n  ext_cli home <ext_id>\n  ext_cli popular <ext_id> [page]\n  ext_cli latest <ext_id> [page]\n  ext_cli details <ext_id> <media_id>\n  ext_cli episodes <ext_id> <media_id>\n  ext_cli videos <ext_id> <episode_id>\n  ext_cli related <ext_id> <media_id>\n  ext_cli schedule <ext_id>"
                .to_string(),
        );
    }

    let cmd = args[0].as_str();
    let ext_id = args[1].as_str();
    let wasm_path = resolve_wasm_path(ext_id)?;
    let wasm_bytes = std::fs::read(&wasm_path)
        .map_err(|e| format!("gagal baca {}: {e}", wasm_path.display()))?;
    let compiled = CompiledExtension::compile(&wasm_bytes).map_err(|e| e.to_string())?;
    let net = NetClient::new().map_err(|e| e.to_string())?;
    let kv = Arc::new(Mutex::new(HashMap::new()));
    let logs = Arc::new(Mutex::new(Vec::new()));
    let sandbox = SandboxLimits::default();
    let mut settings = HashMap::new();
    if let Ok(base) = std::env::var("LUMEN_BASE_URL") {
        settings.insert("base_url".to_string(), base);
    }

    let manifest: ExtensionManifest = compiled
        .call_json(
            "manifest",
            &serde_json::json!({}),
            ext_id,
            &net,
            settings.clone(),
            Arc::clone(&kv),
            Arc::clone(&logs),
            &sandbox,
        )
        .map_err(|e| e.to_string())?;
    println!(
        "Ekstensi: {} v{} (ABI v{}, base_url: {})",
        manifest.name,
        manifest.version,
        compiled.abi_version(),
        manifest.default_base_url
    );

    match cmd {
        "search" => {
            let query = args.get(2).ok_or("argumen <query> wajib diisi")?;
            let page: Page<MediaRef> = compiled
                .call_json(
                    "search",
                    &SearchInput {
                        query: query.clone(),
                        filters: BTreeMap::new(),
                        page: 1,
                    },
                    ext_id,
                    &net,
                    settings.clone(),
                    Arc::clone(&kv),
                    Arc::clone(&logs),
                    &sandbox,
                )
                .map_err(|e| e.to_string())?;
            println!(
                "\nHasil pencarian '{}' ({} judul):",
                query,
                page.items.len()
            );
            for (idx, item) in page.items.iter().take(10).enumerate() {
                println!("  {}. {} [id: {}]", idx + 1, item.title, item.id);
            }

            if let Some(first) = page.items.first() {
                println!(
                    "\n--- Mengambil detail & episode judul pertama: {} ---",
                    first.title
                );
                let details: MediaDetails = compiled
                    .call_json(
                        "details",
                        &IdInput {
                            id: first.id.clone(),
                        },
                        ext_id,
                        &net,
                        settings.clone(),
                        Arc::clone(&kv),
                        Arc::clone(&logs),
                        &sandbox,
                    )
                    .map_err(|e| e.to_string())?;
                println!(
                    "Status: {:?} | Tahun: {:?} | Skor: {:?} | Genre: {}",
                    details.status,
                    details.year,
                    details.rating,
                    details.genres.join(", ")
                );

                let eps: Vec<Episode> = compiled
                    .call_json(
                        "episodes",
                        &IdInput {
                            id: first.id.clone(),
                        },
                        ext_id,
                        &net,
                        settings.clone(),
                        Arc::clone(&kv),
                        Arc::clone(&logs),
                        &sandbox,
                    )
                    .map_err(|e| e.to_string())?;
                println!("Total episode: {}", eps.len());

                if let Some(ep) = eps.last() {
                    println!(
                        "\n--- Memanggil videos() untuk Ep {} [id: {}] ---",
                        ep.number, ep.id
                    );
                    let vids: Vec<VideoSource> = compiled
                        .call_json(
                            "videos",
                            &IdInput { id: ep.id.clone() },
                            ext_id,
                            &net,
                            settings,
                            kv,
                            logs,
                            &sandbox,
                        )
                        .map_err(|e| e.to_string())?;
                    println!("Ditemukan {} sumber video:", vids.len());
                    for v in &vids {
                        println!(
                            "  - [{} | {:?} | {:?}] {}",
                            v.server, v.quality, v.kind, v.url
                        );
                    }
                }
            }
        }
        "home" => {
            let sections: Vec<HomeSection> = compiled
                .call_json(
                    "home",
                    &PageInput { page: 1 },
                    ext_id,
                    &net,
                    settings,
                    kv,
                    logs,
                    &sandbox,
                )
                .map_err(|e| e.to_string())?;
            for sec in sections {
                println!("\n[{}] ({} item)", sec.title, sec.items.len());
                for item in sec.items.iter().take(5) {
                    println!("  - {} ({})", item.title, item.id);
                }
            }
        }
        "details" => {
            let id = args.get(2).ok_or("argumen <media_id> wajib diisi")?;
            let details: MediaDetails = compiled
                .call_json(
                    "details",
                    &IdInput { id: id.clone() },
                    ext_id,
                    &net,
                    settings,
                    kv,
                    logs,
                    &sandbox,
                )
                .map_err(|e| e.to_string())?;
            println!(
                "{}",
                serde_json::to_string_pretty(&details).unwrap_or_default()
            );
        }
        "episodes" => {
            let id = args.get(2).ok_or("argumen <media_id> wajib diisi")?;
            let eps: Vec<Episode> = compiled
                .call_json(
                    "episodes",
                    &IdInput { id: id.clone() },
                    ext_id,
                    &net,
                    settings,
                    kv,
                    logs,
                    &sandbox,
                )
                .map_err(|e| e.to_string())?;
            for ep in eps {
                println!("Ep {:>5} | {} | {:?}", ep.number, ep.id, ep.title);
            }
        }
        "videos" => {
            let id = args.get(2).ok_or("argumen <episode_id> wajib diisi")?;
            let vids: Vec<VideoSource> = compiled
                .call_json(
                    "videos",
                    &IdInput { id: id.clone() },
                    ext_id,
                    &net,
                    settings,
                    kv,
                    logs,
                    &sandbox,
                )
                .map_err(|e| e.to_string())?;
            for v in vids {
                println!("[{} | {:?} | {:?}] {}", v.server, v.quality, v.kind, v.url);
            }
        }
        "popular" | "latest" => {
            let page_num = args
                .get(2)
                .and_then(|s| s.parse::<u32>().ok())
                .unwrap_or(1)
                .max(1);
            let page: Page<MediaRef> = compiled
                .call_json(
                    cmd,
                    &PageInput { page: page_num },
                    ext_id,
                    &net,
                    settings,
                    kv,
                    logs,
                    &sandbox,
                )
                .map_err(|e| e.to_string())?;
            println!(
                "\n[{cmd} halaman {page_num}] ({} item, has_next={})",
                page.items.len(),
                page.has_next
            );
            for item in page.items.iter().take(5) {
                println!(
                    "  - {} ({}) [cover={}]",
                    item.title,
                    item.id,
                    item.cover_url.is_some()
                );
            }
        }
        "related" => {
            let id = args.get(2).ok_or("argumen <media_id> wajib diisi")?;
            let items: Vec<MediaRef> = compiled
                .call_json(
                    "related",
                    &IdInput { id: id.clone() },
                    ext_id,
                    &net,
                    settings,
                    kv,
                    logs,
                    &sandbox,
                )
                .map_err(|e| e.to_string())?;
            println!("\nVideo terkait ({} item):", items.len());
            for item in items.iter().take(5) {
                println!("  - {} ({})", item.title, item.id);
            }
        }
        "filters" => {
            let defs: Vec<FilterDef> = compiled
                .call_json(
                    "filters",
                    &serde_json::json!({}),
                    ext_id,
                    &net,
                    settings,
                    kv,
                    logs,
                    &sandbox,
                )
                .map_err(|e| e.to_string())?;
            println!("\nFilter tersedia ({}):", defs.len());
            for f in defs {
                println!(
                    "  - {} ({}, {:?}, {} opsi)",
                    f.label,
                    f.key,
                    f.kind,
                    f.options.len()
                );
            }
        }
        "filter" => {
            let mut filters = BTreeMap::new();
            let mut page_num: u32 = 1;
            let mut query = String::new();
            let mut i = 2;
            while i < args.len() {
                if args[i] == "--page" && i + 1 < args.len() {
                    page_num = args[i + 1].parse().unwrap_or(1).max(1);
                    i += 2;
                } else if args[i] == "--query" && i + 1 < args.len() {
                    query = args[i + 1].clone();
                    i += 2;
                } else if let Some((k, v)) = args[i].split_once('=') {
                    filters.insert(k.to_string(), v.to_string());
                    i += 1;
                } else {
                    i += 1;
                }
            }
            let page: Page<MediaRef> = compiled
                .call_json(
                    "search",
                    &SearchInput {
                        query: query.clone(),
                        filters: filters.clone(),
                        page: page_num,
                    },
                    ext_id,
                    &net,
                    settings,
                    kv,
                    logs,
                    &sandbox,
                )
                .map_err(|e| e.to_string())?;
            println!(
                "\n[filter q='{}' {:?} halaman {}] ({} item, has_next={})",
                query,
                filters,
                page_num,
                page.items.len(),
                page.has_next
            );
            for item in page.items.iter().take(5) {
                println!("  - {} ({})", item.title, item.id);
            }
        }
        "schedule" => {
            let days: Vec<ScheduleDay> = compiled
                .call_json(
                    "schedule",
                    &serde_json::json!({}),
                    ext_id,
                    &net,
                    settings,
                    kv,
                    logs,
                    &sandbox,
                )
                .map_err(|e| e.to_string())?;
            for day in days {
                println!("{} ({} judul)", day.weekday, day.items.len());
            }
        }
        other => return Err(format!("perintah tidak dikenal: {other}")),
    }

    Ok(())
}

fn resolve_wasm_path(ext_id: &str) -> Result<PathBuf, String> {
    if let Ok(explicit) = std::env::var("LUMEN_EXT_WASM") {
        let p = PathBuf::from(explicit);
        if p.exists() {
            return Ok(p);
        }
    }
    let manifest_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let repo_root = manifest_dir
        .parent()
        .and_then(|p| p.parent())
        .and_then(|p| p.parent())
        .ok_or("gagal menentukan root repo")?;
    let candidates = [
        repo_root
            .join("extensions")
            .join(ext_id)
            .join("target")
            .join("wasm32-unknown-unknown")
            .join("release")
            .join(format!("{ext_id}.wasm")),
        repo_root
            .join("extensions")
            .join(ext_id)
            .join("target")
            .join("wasm32-unknown-unknown")
            .join("debug")
            .join(format!("{ext_id}.wasm")),
    ];
    for c in candidates {
        if c.exists() {
            return Ok(c);
        }
    }
    Err(format!(
        "berkas {ext_id}.wasm belum dikompilasi. Jalankan: cargo build --manifest-path extensions/{ext_id}/Cargo.toml --target wasm32-unknown-unknown --release"
    ))
}
