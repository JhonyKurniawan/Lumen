use std::fs;
use std::path::Path;

use lumen_download::mp4::{convert_bilibili_json_to_srt, is_json_subtitle};
use lumen_ext_host::sha256_hex;
use lumen_model::{HttpRequest, Subtitle};
use lumen_net::NetClient;

/// Converts JSON-encoded subtitle URLs (such as Bilibili.tv `.json` subtitles)
/// into cached local `.srt` files that `libmpv` plays natively without errors.
/// Returns `None` if a `.json` subtitle cannot be fetched or converted so
/// `libmpv` never receives an unsupported `.json` track URL.
pub fn materialize_subtitle(
    cache_root: &Path,
    net: &NetClient,
    ext_id: &str,
    sub: &Subtitle,
) -> Option<Subtitle> {
    if !is_json_subtitle(&sub.url, &sub.format) {
        return Some(sub.clone());
    }
    if !(sub.url.starts_with("http://") || sub.url.starts_with("https://")) {
        return None;
    }

    let sub_dir = cache_root.join("subtitles");
    let _ = fs::create_dir_all(&sub_dir);
    let key = sha256_hex(sub.url.as_bytes());
    let target = sub_dir.join(format!("{key}.srt"));

    if target.is_file() && fs::metadata(&target).map(|m| m.len() > 0).unwrap_or(false) {
        return Some(Subtitle {
            url: target.to_string_lossy().to_string(),
            lang: sub.lang.clone(),
            label: sub.label.clone(),
            format: "srt".to_string(),
        });
    }

    let req = HttpRequest {
        method: "GET".to_string(),
        url: sub.url.clone(),
        headers: Vec::new(),
        body: None,
    };
    let resp = net.fetch_for_extension(ext_id, &req).ok()?;
    if resp.status >= 400 || resp.body.trim().is_empty() {
        return None;
    }
    let srt = convert_bilibili_json_to_srt(&resp.body)?;
    let tmp_path = sub_dir.join(format!("{key}.srt.part"));
    fs::write(&tmp_path, srt.as_bytes()).ok()?;
    if target.exists() {
        let _ = fs::remove_file(&target);
    }
    fs::rename(&tmp_path, &target).ok()?;

    Some(Subtitle {
        url: target.to_string_lossy().to_string(),
        lang: sub.lang.clone(),
        label: sub.label.clone(),
        format: "srt".to_string(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn converts_bilibili_json_cues_to_valid_srt() {
        let raw = r#"{
            "body": [
                {"from": 6.533, "to": 9.467, "content": "Tunggu, jangan tembak."},
                {"from": 10.2, "to": 12.133, "content": "- Lihat sasarannya?\n- Ya."},
                {"from": 13.0, "to": 14.0, "content": "   "}
            ]
        }"#;
        let srt = convert_bilibili_json_to_srt(raw).expect("srt");
        assert!(srt.contains("1\n00:00:06,533 --> 00:00:09,467\nTunggu, jangan tembak.\n"));
        assert!(srt.contains("2\n00:00:10,200 --> 00:00:12,133\n- Lihat sasarannya?\n- Ya.\n"));
        assert!(!srt.contains("\n3\n"));
    }

    #[test]
    fn detects_json_subtitle_urls_with_or_without_query() {
        assert!(is_json_subtitle(
            "https://p.bstarstatic.com/ugc/subtitle/123_subtitle-456.json?v=1",
            "srt"
        ));
        assert!(is_json_subtitle("https://example.test/sub", "json"));
        assert!(!is_json_subtitle("https://example.test/id.srt", "srt"));
    }
}
