use std::collections::HashMap;
use std::path::{Path, PathBuf};

use lumen_db::Database;
use lumen_ext_host::sha256_hex;
use lumen_model::MediaKind;
use lumen_net::NetClient;
use rusqlite::OptionalExtension;

use crate::extensions::CoreError;

pub const DEFAULT_COMPLETE_THRESHOLD_PERCENT: i64 = 90;

pub fn parse_complete_threshold(raw: &str) -> i64 {
    raw.trim()
        .parse::<i64>()
        .unwrap_or(DEFAULT_COMPLETE_THRESHOLD_PERCENT)
        .clamp(50, 99)
}

pub fn complete_threshold_percent(db_path: &Path) -> i64 {
    let Ok(db) = Database::open(db_path) else {
        return DEFAULT_COMPLETE_THRESHOLD_PERCENT;
    };
    let raw: Option<String> = db
        .connection()
        .query_row(
            "SELECT value_json FROM setting WHERE key = 'player_complete_threshold'",
            [],
            |r| r.get(0),
        )
        .optional()
        .ok()
        .flatten();
    match raw {
        Some(raw_val) => {
            let decoded = serde_json::from_str::<String>(&raw_val).unwrap_or(raw_val);
            parse_complete_threshold(&decoded)
        }
        None => DEFAULT_COMPLETE_THRESHOLD_PERCENT,
    }
}

pub fn complete_threshold_percent_for_kind(db_path: &Path, kind: MediaKind) -> i64 {
    match kind {
        MediaKind::Anime | MediaKind::Film => complete_threshold_percent(db_path),
        MediaKind::Video => DEFAULT_COMPLETE_THRESHOLD_PERCENT,
    }
}

pub fn is_completed_for_kind(
    db_path: &Path,
    kind: MediaKind,
    position_ms: i64,
    duration_ms: i64,
) -> bool {
    let pos = position_ms.max(0);
    let dur = duration_ms.max(0);
    if dur <= 0 {
        return false;
    }
    let threshold = complete_threshold_percent_for_kind(db_path, kind);
    pos * 100 >= dur * threshold
}

pub fn get_all_settings(db_path: &Path) -> Result<HashMap<String, String>, CoreError> {
    let db = Database::open(db_path)?;
    let mut stmt = db
        .connection()
        .prepare("SELECT key, value_json FROM setting")?;
    let mut map = default_settings();
    let rows = stmt
        .query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)))?
        .collect::<Result<Vec<_>, _>>()?;
    for (k, raw) in rows {
        let val = serde_json::from_str::<String>(&raw).unwrap_or(raw);
        map.insert(k, val);
    }
    Ok(map)
}

pub fn set_setting(db_path: &Path, key: &str, value: &str) -> Result<(), CoreError> {
    let db = Database::open(db_path)?;
    let normalized = if key == "player_complete_threshold" {
        parse_complete_threshold(value).to_string()
    } else {
        value.to_string()
    };
    let json = serde_json::to_string(&normalized)?;
    db.connection().execute(
        "INSERT INTO setting (key, value_json) VALUES (?1, ?2)
         ON CONFLICT(key) DO UPDATE SET value_json = excluded.value_json",
        rusqlite::params![key, json],
    )?;
    if key == "player_complete_threshold" {
        let threshold = parse_complete_threshold(&normalized);
        db.connection().execute(
            "UPDATE progress
             SET completed = CASE
                 WHEN duration_ms > 0 AND position_ms * 100 >= duration_ms * ?1 THEN 1
                 ELSE 0
             END
             WHERE episode_id IN (
                 SELECT e.id
                 FROM episode e
                 INNER JOIN media m ON m.id = e.media_id
                 WHERE m.kind IN ('anime', 'film')
             )",
            [threshold],
        )?;
    }
    Ok(())
}

pub fn cache_cover_image(app_dir: &Path, net: &NetClient, url: &str) -> Result<PathBuf, CoreError> {
    let trimmed = url.trim();
    if trimmed.is_empty() {
        return Err(CoreError::Message("URL cover kosong".to_string()));
    }
    let cache_dir = app_dir.join("cache").join("images");
    std::fs::create_dir_all(&cache_dir)?;
    let key = sha256_hex(trimmed.as_bytes());
    let file_path = cache_dir.join(format!("{key}.img"));
    if file_path.exists() {
        // Upgrade previously cached `.ico` blobs in place so Flutter can render them.
        if let Ok(existing) = std::fs::read(&file_path) {
            if crate::ico::is_ico(&existing) {
                let converted = crate::ico::normalize_image_bytes(existing);
                let _ = std::fs::write(&file_path, converted);
            }
        }
        return Ok(file_path);
    }
    let bytes = crate::ico::normalize_image_bytes(net.fetch_bytes(trimmed)?);
    std::fs::write(&file_path, bytes)?;
    Ok(file_path)
}

fn default_settings() -> HashMap<String, String> {
    HashMap::from([
        ("theme".to_string(), "light".to_string()),
        ("library_view".to_string(), "grid".to_string()),
        ("last_kind".to_string(), "anime".to_string()),
        ("player_auto_next".to_string(), "true".to_string()),
        ("player_auto_skip".to_string(), "false".to_string()),
        ("player_auto_rotate".to_string(), "true".to_string()),
        ("player_default_quality".to_string(), "highest".to_string()),
        (
            "player_complete_threshold".to_string(),
            DEFAULT_COMPLETE_THRESHOLD_PERCENT.to_string(),
        ),
        ("player_speed".to_string(), "1x".to_string()),
        ("dl_where_lan".to_string(), "pc".to_string()),
        ("dl_where_away".to_string(), "queue".to_string()),
        ("dl_auto_delete".to_string(), "false".to_string()),
        ("dl_auto_delete_days".to_string(), "7".to_string()),
        ("dns_provider".to_string(), "system".to_string()),
        ("dns_custom_url".to_string(), String::new()),
    ])
}
