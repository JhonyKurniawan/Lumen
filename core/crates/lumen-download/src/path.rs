use std::path::{Path, PathBuf};

use lumen_model::{Episode, MediaRef};

pub fn default_download_dir(fallback_app_dir: &Path) -> PathBuf {
    if cfg!(target_os = "android") {
        return fallback_app_dir.join("downloads");
    }
    if let Some(home) = std::env::var_os("USERPROFILE").or_else(|| std::env::var_os("HOME")) {
        return PathBuf::from(home).join("Videos").join("Lumen");
    }
    fallback_app_dir.join("downloads")
}

pub fn episode_output_dir(base_dir: &Path, media: &MediaRef, episode: &Episode) -> PathBuf {
    let ep_label = format_episode_dir_name(episode);
    base_dir
        .join(media.kind.as_str())
        .join(sanitize_segment(&media.source_id))
        .join(sanitize_segment(&media.title))
        .join(sanitize_segment(&ep_label))
}

fn format_episode_dir_name(ep: &Episode) -> String {
    let num = if (ep.number.fract()).abs() < f32::EPSILON {
        format!("Episode {}", ep.number as i64)
    } else {
        format!("Episode {:.1}", ep.number)
    };
    match ep.title.as_deref().map(str::trim) {
        Some(t) if !t.is_empty() && !t.eq_ignore_ascii_case(&num) => format!("{num} - {t}"),
        _ => num,
    }
}

pub fn sanitize_segment(input: &str) -> String {
    let mut out = String::with_capacity(input.len().min(80));
    for ch in input.trim().chars() {
        let invalid =
            matches!(ch, '<' | '>' | ':' | '"' | '/' | '\\' | '|' | '?' | '*') || ch.is_control();
        if invalid {
            out.push('_');
        } else {
            out.push(ch);
        }
        if out.len() >= 76 {
            break;
        }
    }
    let cleaned = out.trim_matches(|c: char| c == '.' || c.is_whitespace());
    if cleaned.is_empty() {
        return "untitled".to_string();
    }
    let upper = cleaned.to_ascii_uppercase();
    let reserved = matches!(
        upper.as_str(),
        "CON"
            | "PRN"
            | "AUX"
            | "NUL"
            | "COM1"
            | "COM2"
            | "COM3"
            | "COM4"
            | "COM5"
            | "COM6"
            | "COM7"
            | "COM8"
            | "COM9"
            | "LPT1"
            | "LPT2"
            | "LPT3"
            | "LPT4"
            | "LPT5"
            | "LPT6"
            | "LPT7"
            | "LPT8"
            | "LPT9"
    );
    if reserved {
        format!("_{cleaned}")
    } else {
        cleaned.to_string()
    }
}
