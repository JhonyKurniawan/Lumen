use std::collections::HashMap;
use std::path::Path;

use lumen_db::Database;
use lumen_model::{Episode, MediaRef};
use rusqlite::OptionalExtension;
use serde::{Deserialize, Serialize};

use crate::library::{now_ms, parse_kind};

pub const BACKUP_FORMAT_VERSION: u32 = 1;

const EXCLUDED_SETTING_KEYS: &[&str] = &[
    "device_id",
    "hub_paired_host",
    "hub_paired_port",
    "hub_paired_cert_sha256",
    "hub_paired_pc_name",
    "hub_last_sync_hlc",
    "hub_schedule_since_ms",
];

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LumenBackup {
    pub format_version: u32,
    pub app_version: String,
    pub exported_at_ms: i64,
    pub categories: Vec<BackupCategory>,
    pub library: Vec<BackupLibraryEntry>,
    pub progress: Vec<BackupProgress>,
    pub history: Vec<BackupHistory>,
    pub skip_marks: Vec<BackupSkipMark>,
    pub repos: Vec<BackupRepo>,
    pub settings: HashMap<String, String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BackupCategory {
    pub kind: String,
    pub name: String,
    pub sort_order: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BackupLibraryEntry {
    pub media: MediaRef,
    pub details_json: Option<String>,
    pub added_at: i64,
    pub last_watched_at: Option<i64>,
    pub category_names: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BackupProgress {
    pub media: MediaRef,
    pub episode: Episode,
    pub position_ms: i64,
    pub duration_ms: i64,
    pub completed: bool,
    pub updated_at: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BackupHistory {
    pub media: MediaRef,
    pub episode: Episode,
    pub position_ms: i64,
    pub watched_at: i64,
    pub device_id: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BackupSkipMark {
    pub source_id: String,
    pub remote_id: String,
    pub intro_start_ms: Option<i64>,
    pub intro_end_ms: Option<i64>,
    pub outro_start_ms: Option<i64>,
    pub updated_at: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BackupRepo {
    pub url: String,
    pub name: String,
    pub public_key: String,
}

#[derive(Debug, Clone, Default)]
pub struct RestoreSummary {
    pub categories: u32,
    pub library_entries: u32,
    pub progress_items: u32,
    pub history_items: u32,
    pub skip_marks: u32,
    pub repos: u32,
    pub settings: u32,
}

/// Exports user library, categories, progress, skip marks, local history, repo list, and
/// non-secret settings to a portable JSON string. Never exports cookies, tokens, or passwords.
pub fn export_backup_json(db_path: &Path) -> Result<String, String> {
    let db = Database::open(db_path).map_err(|e| e.to_string())?;
    let conn = db.connection();

    let categories: Vec<BackupCategory> = {
        let mut s = conn
            .prepare("SELECT kind, name, sort_order FROM category ORDER BY kind, sort_order, name")
            .map_err(|e| e.to_string())?;
        let rows = s
            .query_map([], |r| {
                Ok(BackupCategory {
                    kind: r.get(0)?,
                    name: r.get(1)?,
                    sort_order: r.get(2)?,
                })
            })
            .map_err(|e| e.to_string())?
            .collect::<Result<Vec<_>, _>>()
            .map_err(|e| e.to_string())?;
        rows
    };

    let library: Vec<BackupLibraryEntry> = {
        let mut s = conn
            .prepare(
                "SELECT m.id, m.source_id, m.remote_id, m.kind, m.title, m.cover_url, m.url,
                        m.details_json, le.added_at, le.last_watched_at
                 FROM library_entry le
                 INNER JOIN media m ON m.id = le.media_id
                 ORDER BY le.added_at ASC",
            )
            .map_err(|e| e.to_string())?;
        let raw = s
            .query_map([], |r| {
                let k: String = r.get(3)?;
                Ok((
                    r.get::<_, i64>(0)?,
                    MediaRef {
                        source_id: r.get(1)?,
                        id: r.get(2)?,
                        kind: parse_kind(&k),
                        title: r.get(4)?,
                        cover_url: r.get(5)?,
                        url: r.get(6)?,
                        duration: None,
                    },
                    r.get::<_, Option<String>>(7)?,
                    r.get::<_, i64>(8)?,
                    r.get::<_, Option<i64>>(9)?,
                ))
            })
            .map_err(|e| e.to_string())?
            .collect::<Result<Vec<_>, _>>()
            .map_err(|e| e.to_string())?;
        drop(s);

        let mut cstmt = conn
            .prepare(
                "SELECT c.name FROM category c
                 INNER JOIN library_category lc ON lc.category_id = c.id
                 WHERE lc.media_id = ?1 ORDER BY c.sort_order, c.name",
            )
            .map_err(|e| e.to_string())?;
        let mut out = Vec::with_capacity(raw.len());
        for (mid, media, details_json, added_at, last_watched_at) in raw {
            let names: Vec<String> = cstmt
                .query_map([mid], |r| r.get(0))
                .map_err(|e| e.to_string())?
                .filter_map(Result::ok)
                .collect();
            out.push(BackupLibraryEntry {
                media,
                details_json,
                added_at,
                last_watched_at,
                category_names: names,
            });
        }
        out
    };

    let progress: Vec<BackupProgress> = {
        let mut s = conn
            .prepare(
                "SELECT m.source_id, m.remote_id, m.kind, m.title, m.cover_url, m.url,
                        e.remote_id, e.number, e.title, e.released_at,
                        p.position_ms, p.duration_ms, p.completed, p.updated_at
                 FROM progress p
                 INNER JOIN episode e ON e.id = p.episode_id
                 INNER JOIN media m ON m.id = e.media_id",
            )
            .map_err(|e| e.to_string())?;
        let rows = s
            .query_map([], |r| {
                let k: String = r.get(2)?;
                Ok(BackupProgress {
                    media: MediaRef {
                        source_id: r.get(0)?,
                        id: r.get(1)?,
                        kind: parse_kind(&k),
                        title: r.get(3)?,
                        cover_url: r.get(4)?,
                        url: r.get(5)?,
                        duration: None,
                    },
                    episode: Episode {
                        id: r.get(6)?,
                        number: r.get::<_, f64>(7)? as f32,
                        title: r.get(8)?,
                        released_at: r.get(9)?,
                    },
                    position_ms: r.get(10)?,
                    duration_ms: r.get(11)?,
                    completed: r.get::<_, i64>(12)? != 0,
                    updated_at: r.get(13)?,
                })
            })
            .map_err(|e| e.to_string())?
            .collect::<Result<Vec<_>, _>>()
            .map_err(|e| e.to_string())?;
        rows
    };

    let history: Vec<BackupHistory> = {
        let mut s = conn
            .prepare(
                "SELECT m.source_id, m.remote_id, m.kind, m.title, m.cover_url, m.url,
                        e.remote_id, e.number, e.title, e.released_at,
                        h.position_ms, h.watched_at, h.device_id
                 FROM history h
                 INNER JOIN episode e ON e.id = h.episode_id
                 INNER JOIN media m ON m.id = h.media_id
                 ORDER BY h.watched_at DESC LIMIT 1000",
            )
            .map_err(|e| e.to_string())?;
        let rows = s
            .query_map([], |r| {
                let k: String = r.get(2)?;
                Ok(BackupHistory {
                    media: MediaRef {
                        source_id: r.get(0)?,
                        id: r.get(1)?,
                        kind: parse_kind(&k),
                        title: r.get(3)?,
                        cover_url: r.get(4)?,
                        url: r.get(5)?,
                        duration: None,
                    },
                    episode: Episode {
                        id: r.get(6)?,
                        number: r.get::<_, f64>(7)? as f32,
                        title: r.get(8)?,
                        released_at: r.get(9)?,
                    },
                    position_ms: r.get(10)?,
                    watched_at: r.get(11)?,
                    device_id: r.get(12)?,
                })
            })
            .map_err(|e| e.to_string())?
            .collect::<Result<Vec<_>, _>>()
            .map_err(|e| e.to_string())?;
        rows
    };

    let skip_marks: Vec<BackupSkipMark> = {
        let mut s = conn
            .prepare(
                "SELECT m.source_id, m.remote_id, sm.intro_start_ms, sm.intro_end_ms,
                        sm.outro_start_ms, sm.updated_at
                 FROM skip_mark sm
                 INNER JOIN media m ON m.id = sm.media_id",
            )
            .map_err(|e| e.to_string())?;
        let rows = s
            .query_map([], |r| {
                Ok(BackupSkipMark {
                    source_id: r.get(0)?,
                    remote_id: r.get(1)?,
                    intro_start_ms: r.get(2)?,
                    intro_end_ms: r.get(3)?,
                    outro_start_ms: r.get(4)?,
                    updated_at: r.get(5)?,
                })
            })
            .map_err(|e| e.to_string())?
            .collect::<Result<Vec<_>, _>>()
            .map_err(|e| e.to_string())?;
        rows
    };

    let repos: Vec<BackupRepo> = {
        let mut s = conn
            .prepare("SELECT url, name, public_key FROM repo ORDER BY name")
            .map_err(|e| e.to_string())?;
        let rows = s
            .query_map([], |r| {
                Ok(BackupRepo {
                    url: r.get(0)?,
                    name: r.get(1)?,
                    public_key: r.get(2)?,
                })
            })
            .map_err(|e| e.to_string())?
            .collect::<Result<Vec<_>, _>>()
            .map_err(|e| e.to_string())?;
        rows
    };

    let mut settings = crate::settings::get_all_settings(db_path).map_err(|e| e.to_string())?;
    for key in EXCLUDED_SETTING_KEYS {
        settings.remove(*key);
    }

    let backup = LumenBackup {
        format_version: BACKUP_FORMAT_VERSION,
        app_version: env!("CARGO_PKG_VERSION").to_string(),
        exported_at_ms: now_ms(),
        categories,
        library,
        progress,
        history,
        skip_marks,
        repos,
        settings,
    };
    serde_json::to_string_pretty(&backup).map_err(|e| e.to_string())
}

pub fn export_backup_to_file(db_path: &Path, output_path: &Path) -> Result<String, String> {
    let json = export_backup_json(db_path)?;
    if let Some(parent) = output_path.parent() {
        if !parent.as_os_str().is_empty() {
            std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
        }
    }
    std::fs::write(output_path, &json).map_err(|e| e.to_string())?;
    Ok(output_path.to_string_lossy().to_string())
}

pub fn import_backup_from_file(
    db_path: &Path,
    input_path: &Path,
) -> Result<RestoreSummary, String> {
    let raw = std::fs::read_to_string(input_path).map_err(|e| e.to_string())?;
    import_backup_json(db_path, &raw)
}

pub fn import_backup_json(db_path: &Path, raw_json: &str) -> Result<RestoreSummary, String> {
    let data: LumenBackup = serde_json::from_str(raw_json.trim())
        .map_err(|e| format!("file backup tidak valid: {e}"))?;
    if data.format_version == 0 || data.format_version > BACKUP_FORMAT_VERSION {
        return Err(format!(
            "versi backup v{} tidak didukung (maksimum v{BACKUP_FORMAT_VERSION})",
            data.format_version
        ));
    }

    let db = Database::open(db_path).map_err(|e| e.to_string())?;
    let conn = db.connection();
    let tx = conn.unchecked_transaction().map_err(|e| e.to_string())?;
    let mut summary = RestoreSummary::default();

    for c in &data.categories {
        let name = c.name.trim();
        if name.is_empty() || name.eq_ignore_ascii_case("favorit") {
            continue;
        }
        let kind = parse_kind(&c.kind);
        tx.execute(
            "INSERT INTO category (kind, name, sort_order) VALUES (?1, ?2, ?3)
             ON CONFLICT(kind, name) DO UPDATE SET sort_order = excluded.sort_order",
            rusqlite::params![kind.as_str(), name, c.sort_order],
        )
        .map_err(|e| e.to_string())?;
        summary.categories += 1;
    }

    for entry in &data.library {
        let mid = upsert_media_tx(
            &tx,
            &entry.media,
            entry.details_json.as_deref(),
            entry.added_at,
        )?;
        tx.execute(
            "INSERT INTO library_entry (media_id, added_at, last_watched_at)
             VALUES (?1, ?2, ?3)
             ON CONFLICT(media_id) DO UPDATE SET
               added_at = MIN(library_entry.added_at, excluded.added_at),
               last_watched_at = MAX(COALESCE(library_entry.last_watched_at, 0), COALESCE(excluded.last_watched_at, 0))",
            rusqlite::params![mid, entry.added_at, entry.last_watched_at],
        )
        .map_err(|e| e.to_string())?;
        tx.execute("DELETE FROM library_category WHERE media_id = ?1", [mid])
            .map_err(|e| e.to_string())?;
        for cname in &entry.category_names {
            let trimmed = cname.trim();
            if trimmed.is_empty() || trimmed.eq_ignore_ascii_case("favorit") {
                continue;
            }
            tx.execute(
                "INSERT OR IGNORE INTO category (kind, name, sort_order) VALUES (?1, ?2, 0)",
                rusqlite::params![entry.media.kind.as_str(), trimmed],
            )
            .map_err(|e| e.to_string())?;
            let cid: i64 = tx
                .query_row(
                    "SELECT id FROM category WHERE kind = ?1 AND name = ?2",
                    rusqlite::params![entry.media.kind.as_str(), trimmed],
                    |r| r.get(0),
                )
                .map_err(|e| e.to_string())?;
            tx.execute(
                "INSERT OR IGNORE INTO library_category (media_id, category_id) VALUES (?1, ?2)",
                rusqlite::params![mid, cid],
            )
            .map_err(|e| e.to_string())?;
        }
        summary.library_entries += 1;
    }

    for p in &data.progress {
        let mid = upsert_media_tx(&tx, &p.media, None, p.updated_at)?;
        let eid = upsert_episode_tx(&tx, mid, &p.episode)?;
        tx.execute(
            "INSERT INTO progress (episode_id, position_ms, duration_ms, completed, updated_at)
             VALUES (?1, ?2, ?3, ?4, ?5)
             ON CONFLICT(episode_id) DO UPDATE SET
               position_ms = CASE WHEN excluded.updated_at >= progress.updated_at THEN excluded.position_ms ELSE progress.position_ms END,
               duration_ms = CASE WHEN excluded.duration_ms > 0 THEN excluded.duration_ms ELSE progress.duration_ms END,
               completed = CASE WHEN excluded.updated_at >= progress.updated_at THEN excluded.completed ELSE progress.completed END,
               updated_at = MAX(progress.updated_at, excluded.updated_at)",
            rusqlite::params![eid, p.position_ms, p.duration_ms, i32::from(p.completed), p.updated_at],
        )
        .map_err(|e| e.to_string())?;
        summary.progress_items += 1;
    }

    for h in &data.history {
        let mid = upsert_media_tx(&tx, &h.media, None, h.watched_at)?;
        let eid = upsert_episode_tx(&tx, mid, &h.episode)?;
        let dup: Option<i64> = tx
            .query_row(
                "SELECT 1 FROM history WHERE episode_id = ?1 AND watched_at = ?2 AND device_id = ?3 LIMIT 1",
                rusqlite::params![eid, h.watched_at, h.device_id],
                |r| r.get(0),
            )
            .optional()
            .map_err(|e| e.to_string())?;
        if dup.is_none() {
            tx.execute(
                "INSERT INTO history (media_id, episode_id, position_ms, watched_at, device_id)
                 VALUES (?1, ?2, ?3, ?4, ?5)",
                rusqlite::params![mid, eid, h.position_ms, h.watched_at, h.device_id],
            )
            .map_err(|e| e.to_string())?;
            summary.history_items += 1;
        }
    }

    for sm in &data.skip_marks {
        let mid: Option<i64> = tx
            .query_row(
                "SELECT id FROM media WHERE source_id = ?1 AND remote_id = ?2",
                rusqlite::params![sm.source_id, sm.remote_id],
                |r| r.get(0),
            )
            .optional()
            .map_err(|e| e.to_string())?;
        if let Some(m) = mid {
            tx.execute(
                "INSERT INTO skip_mark (media_id, intro_start_ms, intro_end_ms, outro_start_ms, updated_at)
                 VALUES (?1, ?2, ?3, ?4, ?5)
                 ON CONFLICT(media_id) DO UPDATE SET
                   intro_start_ms = COALESCE(excluded.intro_start_ms, skip_mark.intro_start_ms),
                   intro_end_ms = COALESCE(excluded.intro_end_ms, skip_mark.intro_end_ms),
                   outro_start_ms = COALESCE(excluded.outro_start_ms, skip_mark.outro_start_ms),
                   updated_at = MAX(skip_mark.updated_at, excluded.updated_at)",
                rusqlite::params![m, sm.intro_start_ms, sm.intro_end_ms, sm.outro_start_ms, sm.updated_at],
            )
            .map_err(|e| e.to_string())?;
            summary.skip_marks += 1;
        }
    }

    for r in &data.repos {
        tx.execute(
            "INSERT OR IGNORE INTO repo (url, name, public_key) VALUES (?1, ?2, ?3)",
            rusqlite::params![r.url, r.name, r.public_key],
        )
        .map_err(|e| e.to_string())?;
        summary.repos += 1;
    }

    for (k, v) in &data.settings {
        if EXCLUDED_SETTING_KEYS.contains(&k.as_str()) || k == "dl_dir" {
            continue;
        }
        let val_json = serde_json::to_string(v).map_err(|e| e.to_string())?;
        tx.execute(
            "INSERT INTO setting (key, value_json) VALUES (?1, ?2)
             ON CONFLICT(key) DO UPDATE SET value_json = excluded.value_json",
            rusqlite::params![k, val_json],
        )
        .map_err(|e| e.to_string())?;
        summary.settings += 1;
    }

    tx.commit().map_err(|e| e.to_string())?;
    Ok(summary)
}

fn upsert_media_tx(
    conn: &rusqlite::Connection,
    media: &MediaRef,
    details_json: Option<&str>,
    ts: i64,
) -> Result<i64, String> {
    conn.execute(
        "INSERT INTO media (source_id, remote_id, kind, title, cover_url, url, details_json, updated_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
         ON CONFLICT(source_id, remote_id) DO UPDATE SET
           title = excluded.title,
           cover_url = COALESCE(excluded.cover_url, media.cover_url),
           url = excluded.url,
           details_json = COALESCE(excluded.details_json, media.details_json),
           updated_at = MAX(media.updated_at, excluded.updated_at)",
        rusqlite::params![
            media.source_id,
            media.id,
            media.kind.as_str(),
            media.title,
            media.cover_url,
            media.url,
            details_json,
            ts
        ],
    )
    .map_err(|e| e.to_string())?;
    conn.query_row(
        "SELECT id FROM media WHERE source_id = ?1 AND remote_id = ?2",
        rusqlite::params![media.source_id, media.id],
        |r| r.get(0),
    )
    .map_err(|e| e.to_string())
}

fn upsert_episode_tx(
    conn: &rusqlite::Connection,
    media_id: i64,
    ep: &Episode,
) -> Result<i64, String> {
    conn.execute(
        "INSERT INTO episode (media_id, remote_id, number, title, released_at)
         VALUES (?1, ?2, ?3, ?4, ?5)
         ON CONFLICT(media_id, remote_id) DO UPDATE SET
           number = excluded.number,
           title = COALESCE(excluded.title, episode.title),
           released_at = COALESCE(excluded.released_at, episode.released_at)",
        rusqlite::params![
            media_id,
            ep.id,
            f64::from(ep.number),
            ep.title,
            ep.released_at
        ],
    )
    .map_err(|e| e.to_string())?;
    conn.query_row(
        "SELECT id FROM episode WHERE media_id = ?1 AND remote_id = ?2",
        rusqlite::params![media_id, ep.id],
        |r| r.get(0),
    )
    .map_err(|e| e.to_string())
}

#[cfg(test)]
mod tests {
    use lumen_model::MediaKind;
    use tempfile::TempDir;

    use super::*;
    use crate::library::{self, CategoryFilter, DownloadFilter, LibrarySort};
    use crate::playback;
    use crate::settings;

    #[test]
    fn backup_device_a_restores_completely_into_fresh_device_b() {
        let tmp = TempDir::new().expect("tmp");
        let db_a = tmp.path().join("device_a.db");
        let db_b = tmp.path().join("device_b.db");
        let backup_file = tmp.path().join("lumen_backup.json");
        let _ = Database::open(&db_a).expect("open a");
        let _ = Database::open(&db_b).expect("open b");

        // Populate Device A: categories, multi-category anime, virtual Favorit anime, progress, skip mark, settings, device secret.
        let c1 = library::create_category(&db_a, MediaKind::Anime, "Ongoing").expect("c1");
        let c2 = library::create_category(&db_a, MediaKind::Anime, "Rewatch").expect("c2");
        let m1 = MediaRef {
            source_id: "otakudesu".into(),
            id: "frieren".into(),
            kind: MediaKind::Anime,
            title: "Frieren".into(),
            cover_url: Some("https://cdn.test/frieren.jpg".into()),
            url: "https://otakudesu.blog/anime/frieren/".into(),
            duration: None,
        };
        let m2 = MediaRef {
            source_id: "otakudesu".into(),
            id: "bocchi".into(),
            kind: MediaKind::Anime,
            title: "Bocchi the Rock".into(),
            cover_url: None,
            url: "https://otakudesu.blog/anime/bocchi/".into(),
            duration: None,
        };
        library::add_to_library(&db_a, &m1, &[c1.id, c2.id]).expect("add m1");
        library::add_to_library(&db_a, &m2, &[]).expect("add m2 uncategorized");

        let ep3 = Episode {
            id: "ep-3".into(),
            number: 3.0,
            title: Some("Bunga Bulan".into()),
            released_at: None,
        };
        playback::save_progress(&db_a, &m1, &ep3, 612_000, 1_440_000, "dev-a").expect("prog");
        playback::save_skip_mark(
            &db_a,
            "otakudesu",
            "frieren",
            Some(85_000),
            Some(170_000),
            None,
        )
        .expect("skip");
        settings::set_setting(&db_a, "theme", "dark").expect("theme");
        settings::set_setting(&db_a, "device_id", "secret-dev-a").expect("dev");
        settings::set_setting(&db_a, "hub_paired_host", "192.168.1.99").expect("hub");

        // Export backup file on Device A.
        export_backup_to_file(&db_a, &backup_file).expect("export");
        let exported_text = std::fs::read_to_string(&backup_file).expect("read");
        assert!(!exported_text.contains("secret-dev-a"));
        assert!(!exported_text.contains("192.168.1.99"));

        // Restore into brand-new empty Device B.
        let summary = import_backup_from_file(&db_b, &backup_file).expect("import");
        assert_eq!(summary.categories, 2);
        assert_eq!(summary.library_entries, 2);
        assert_eq!(summary.progress_items, 1);
        assert_eq!(summary.skip_marks, 1);

        let view_b = library::query_library(
            &db_b,
            MediaKind::Anime,
            &CategoryFilter::All,
            LibrarySort::Name,
            DownloadFilter::All,
            None,
        )
        .expect("view b");
        assert_eq!(view_b.items.len(), 2);
        assert_eq!(view_b.categories.len(), 2);
        assert!(view_b.has_virtual_favorites);
        let frieren = view_b
            .items
            .iter()
            .find(|i| i.media.id == "frieren")
            .expect("frieren");
        assert_eq!(frieren.category_ids.len(), 2);

        let cont_b = library::continue_watching(&db_b, MediaKind::Anime).expect("cont b");
        assert_eq!(cont_b.len(), 1);
        assert_eq!(cont_b[0].position_ms, 612_000);
        assert_eq!(cont_b[0].episode_id, "ep-3");

        let skip_b = playback::get_skip_mark(&db_b, "otakudesu", "frieren")
            .expect("skip b")
            .expect("present");
        assert_eq!(skip_b.intro_start_ms, Some(85_000));
        assert_eq!(skip_b.intro_end_ms, Some(170_000));

        let settings_b = settings::get_all_settings(&db_b).expect("settings b");
        assert_eq!(settings_b.get("theme").map(String::as_str), Some("dark"));
        assert!(!settings_b.contains_key("device_id"));
    }
}
