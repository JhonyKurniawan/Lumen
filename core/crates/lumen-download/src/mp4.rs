use std::fs::{self, OpenOptions};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU8, Ordering};

use lumen_model::{Subtitle, VideoSource};
use reqwest::blocking::Client;
use reqwest::header::{HeaderMap, HeaderName, HeaderValue, RANGE};
use reqwest::StatusCode;

use crate::error::DownloadError;

pub const CTRL_RUNNING: u8 = 0;
pub const CTRL_PAUSED: u8 = 1;
pub const CTRL_CANCELLED: u8 = 2;
pub const CTRL_INTERRUPTED: u8 = 3;

const CHUNK_SIZE: usize = 64 * 1024;
const PROGRESS_REPORT_STEP: u64 = 128 * 1024;

pub fn check_control(flag: &AtomicU8) -> Result<(), DownloadError> {
    match flag.load(Ordering::SeqCst) {
        CTRL_RUNNING => Ok(()),
        CTRL_PAUSED => Err(DownloadError::Paused),
        CTRL_CANCELLED => Err(DownloadError::Cancelled),
        _ => Err(DownloadError::Interrupted),
    }
}

pub const LUMEN_AUDIO_URL_HEADER: &str = "X-Lumen-Audio-Url";

pub fn build_header_map(headers: &[(String, String)]) -> Result<HeaderMap, DownloadError> {
    let mut map = HeaderMap::new();
    for (k, v) in headers {
        if k.to_ascii_lowercase().starts_with("x-lumen-") {
            continue;
        }
        let name = HeaderName::from_bytes(k.as_bytes())
            .map_err(|e| DownloadError::Message(format!("header tidak valid {k}: {e}")))?;
        let val = HeaderValue::from_str(v)
            .map_err(|e| DownloadError::Message(format!("nilai header tidak valid {k}: {e}")))?;
        map.insert(name, val);
    }
    Ok(map)
}

fn extract_audio_url(headers: &[(String, String)]) -> Option<String> {
    headers
        .iter()
        .find(|(k, _)| k.eq_ignore_ascii_case(LUMEN_AUDIO_URL_HEADER))
        .map(|(_, v)| v.trim().to_string())
        .filter(|v| !v.is_empty())
}

pub fn download_mp4<F>(
    client: &Client,
    source: &VideoSource,
    output_dir: &Path,
    ctrl: &AtomicU8,
    mut on_progress: F,
) -> Result<PathBuf, DownloadError>
where
    F: FnMut(i64, Option<i64>),
{
    fs::create_dir_all(output_dir)?;
    let final_path = output_dir.join("video.mp4");
    let part_path = output_dir.join("video.mp4.part");

    let existing = fs::metadata(&part_path).map(|m| m.len()).unwrap_or(0);
    let mut headers = build_header_map(&source.headers)?;
    if existing > 0 {
        let range_val = HeaderValue::from_str(&format!("bytes={existing}-"))
            .map_err(|e| DownloadError::Message(e.to_string()))?;
        headers.insert(RANGE, range_val);
    }

    let mut resp = client.get(&source.url).headers(headers).send()?;
    let status = resp.status();

    if status == StatusCode::RANGE_NOT_SATISFIABLE && existing > 0 {
        if let Some(total) = parse_content_range_total(resp.headers()) {
            if existing >= total {
                fs::rename(&part_path, &final_path)?;
                if let Some(audio_url) = extract_audio_url(&source.headers) {
                    if !output_dir.join("audio.m4a").is_file() {
                        download_companion_audio(
                            client,
                            &audio_url,
                            &source.headers,
                            output_dir,
                            ctrl,
                        )?;
                    }
                }
                download_subtitles(client, &source.subtitles, &source.headers, output_dir);
                on_progress(existing as i64, Some(total as i64));
                return Ok(final_path);
            }
        }
        // Retry from byte 0 if server rejected the offset.
        let _ = fs::remove_file(&part_path);
        let fresh_headers = build_header_map(&source.headers)?;
        resp = client
            .get(&source.url)
            .headers(fresh_headers)
            .send()?
            .error_for_status()?;
    } else if !status.is_success() {
        return Err(DownloadError::Message(format!(
            "server mengembalikan HTTP {}",
            status.as_u16()
        )));
    }

    let resumed = resp.status() == StatusCode::PARTIAL_CONTENT && existing > 0;
    let total_bytes: Option<u64> = if resumed {
        parse_content_range_total(resp.headers())
            .or_else(|| resp.content_length().map(|c| existing + c))
    } else {
        resp.content_length()
    };

    let mut file = if resumed {
        OpenOptions::new()
            .create(true)
            .append(true)
            .open(&part_path)?
    } else {
        OpenOptions::new()
            .create(true)
            .write(true)
            .truncate(true)
            .open(&part_path)?
    };

    let mut written: u64 = if resumed { existing } else { 0 };
    let mut since_report: u64 = 0;
    on_progress(written as i64, total_bytes.map(|t| t as i64));

    let mut buf = vec![0u8; CHUNK_SIZE];
    loop {
        check_control(ctrl)?;
        let n = resp.read(&mut buf)?;
        if n == 0 {
            break;
        }
        file.write_all(&buf[..n])?;
        written += n as u64;
        since_report += n as u64;
        if since_report >= PROGRESS_REPORT_STEP {
            file.flush()?;
            on_progress(written as i64, total_bytes.map(|t| t as i64));
            since_report = 0;
        }
    }

    file.flush()?;
    drop(file);
    on_progress(written as i64, total_bytes.map(|t| t as i64));

    if final_path.exists() {
        let _ = fs::remove_file(&final_path);
    }
    fs::rename(&part_path, &final_path)?;

    if let Some(audio_url) = extract_audio_url(&source.headers) {
        download_companion_audio(client, &audio_url, &source.headers, output_dir, ctrl)?;
    }

    download_subtitles(client, &source.subtitles, &source.headers, output_dir);
    Ok(final_path)
}

fn download_companion_audio(
    client: &Client,
    audio_url: &str,
    source_headers: &[(String, String)],
    output_dir: &Path,
    ctrl: &AtomicU8,
) -> Result<(), DownloadError> {
    let final_audio = output_dir.join("audio.m4a");
    let part_audio = output_dir.join("audio.m4a.part");
    let headers = build_header_map(source_headers)?;
    let mut resp = client
        .get(audio_url)
        .headers(headers)
        .send()?
        .error_for_status()?;
    let mut file = OpenOptions::new()
        .create(true)
        .write(true)
        .truncate(true)
        .open(&part_audio)?;
    let mut buf = vec![0u8; CHUNK_SIZE];
    loop {
        check_control(ctrl)?;
        let n = resp.read(&mut buf)?;
        if n == 0 {
            break;
        }
        file.write_all(&buf[..n])?;
    }
    file.flush()?;
    drop(file);
    if final_audio.exists() {
        let _ = fs::remove_file(&final_audio);
    }
    fs::rename(&part_audio, &final_audio)?;
    Ok(())
}

pub fn is_json_subtitle(url: &str, format: &str) -> bool {
    if format.eq_ignore_ascii_case("json") {
        return true;
    }
    let path_only = url
        .split(['?', '#'])
        .next()
        .unwrap_or(url)
        .to_ascii_lowercase();
    path_only.ends_with(".json")
}

/// Converts Bilibili's JSON subtitle format (`{"body":[{"from":6.5,"to":9.4,"content":"..."}]}`)
/// into standard SubRip (`.srt`) text supported natively by `libmpv`.
pub fn convert_bilibili_json_to_srt(raw_json: &str) -> Option<String> {
    let val: serde_json::Value = serde_json::from_str(raw_json).ok()?;
    let cues = val.get("body")?.as_array()?;
    let mut out = String::new();
    let mut idx = 0usize;
    for cue in cues {
        let content = cue
            .get("content")
            .and_then(serde_json::Value::as_str)
            .map(str::trim)
            .unwrap_or("");
        if content.is_empty() {
            continue;
        }
        let from_s = cue
            .get("from")
            .and_then(serde_json::Value::as_f64)
            .unwrap_or(0.0)
            .max(0.0);
        let to_s = cue
            .get("to")
            .and_then(serde_json::Value::as_f64)
            .unwrap_or(from_s + 1.0)
            .max(from_s + 0.05);
        idx += 1;
        let start = format_srt_ts(from_s);
        let end = format_srt_ts(to_s);
        out.push_str(&format!("{idx}\n{start} --> {end}\n{content}\n\n"));
    }
    (!out.is_empty()).then_some(out)
}

fn format_srt_ts(seconds: f64) -> String {
    let total_ms = (seconds * 1000.0).round().max(0.0) as u64;
    let ms = total_ms % 1000;
    let total_sec = total_ms / 1000;
    let sec = total_sec % 60;
    let total_min = total_sec / 60;
    let min = total_min % 60;
    let hr = total_min / 60;
    format!("{hr:02}:{min:02}:{sec:02},{ms:03}")
}

pub fn download_subtitles(
    client: &Client,
    subtitles: &[Subtitle],
    source_headers: &[(String, String)],
    output_dir: &Path,
) {
    let Ok(headers) = build_header_map(source_headers) else {
        return;
    };
    for (idx, sub) in subtitles.iter().enumerate() {
        let is_json = is_json_subtitle(&sub.url, &sub.format);
        let ext = if is_json {
            "srt"
        } else {
            match sub.format.as_str() {
                "srt" => "srt",
                "ass" => "ass",
                _ => "vtt",
            }
        };
        let lang = sub
            .lang
            .chars()
            .filter(|c| c.is_ascii_alphanumeric() || *c == '-' || *c == '_')
            .collect::<String>();
        let lang_part = if lang.is_empty() {
            "sub".to_string()
        } else {
            lang
        };
        let target = output_dir.join(format!("sub_{idx}_{lang_part}.{ext}"));
        if target.exists() {
            continue;
        }
        let local_src = Path::new(&sub.url);
        if local_src.is_file() {
            let _ = fs::copy(local_src, &target);
            continue;
        }
        if let Ok(resp) = client.get(&sub.url).headers(headers.clone()).send() {
            if resp.status().is_success() {
                if let Ok(bytes) = resp.bytes() {
                    if is_json {
                        if let Ok(text) = std::str::from_utf8(&bytes) {
                            if let Some(srt) = convert_bilibili_json_to_srt(text) {
                                let _ = fs::write(&target, srt.as_bytes());
                            }
                        }
                    } else {
                        let _ = fs::write(&target, &bytes);
                    }
                }
            }
        }
    }
}

fn parse_content_range_total(headers: &HeaderMap) -> Option<u64> {
    let val = headers.get(reqwest::header::CONTENT_RANGE)?.to_str().ok()?;
    let total_str = val.rsplit('/').next()?;
    total_str.trim().parse::<u64>().ok()
}
