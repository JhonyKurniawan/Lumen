pub mod hlc;

use std::path::Path;
use std::str::FromStr;

use lumen_db::Database;
use lumen_model::{Episode, MediaRef};
use rusqlite::{Connection, OptionalExtension};
use serde::{Deserialize, Serialize};
use thiserror::Error;

pub use hlc::{Hlc, HlcClock};

#[derive(Debug, Error)]
pub enum SyncError {
    #[error("kesalahan basis data: {0}")]
    Db(#[from] lumen_db::DbError),
    #[error("kesalahan SQLite: {0}")]
    Sqlite(#[from] rusqlite::Error),
    #[error("kesalahan JSON: {0}")]
    Json(#[from] serde_json::Error),
    #[error("{0}")]
    Invalid(String),
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SyncChange {
    pub entity: String,
    pub entity_key: String,
    pub payload_json: String,
    pub hlc: String,
    pub device_id: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CategoryPayload {
    pub kind: String,
    pub name: String,
    pub sort_order: i64,
    pub deleted: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LibraryEntryPayload {
    pub media: MediaRef,
    pub added_at: i64,
    pub last_watched_at: Option<i64>,
    pub category_names: Vec<String>,
    pub deleted: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ProgressPayload {
    pub media: MediaRef,
    pub episode: Episode,
    pub position_ms: i64,
    pub duration_ms: i64,
    pub completed: bool,
    pub updated_at: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SkipMarkPayload {
    pub source_id: String,
    pub remote_id: String,
    pub intro_start_ms: Option<i64>,
    pub intro_end_ms: Option<i64>,
    pub outro_start_ms: Option<i64>,
    pub updated_at: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HistoryPayload {
    pub media: MediaRef,
    pub episode: Episode,
    pub position_ms: i64,
    pub watched_at: i64,
    pub device_id: String,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct MergeReport {
    pub applied: usize,
    pub skipped_stale: usize,
    pub skipped_duplicate: usize,
    pub latest_hlc: Option<String>,
}

pub fn load_clock(db_path: &Path, device_id: &str) -> Result<HlcClock, SyncError> {
    let db = Database::open(db_path)?;
    let max_hlc: Option<String> = db
        .connection()
        .query_row("SELECT MAX(hlc) FROM change_log", [], |r| r.get(0))
        .optional()?
        .flatten();
    if let Some(raw) = max_hlc {
        if let Ok(parsed) = Hlc::from_str(&raw) {
            return Ok(HlcClock::with_initial(device_id, &parsed));
        }
    }
    Ok(HlcClock::new(device_id))
}

pub fn record_change<T: Serialize>(
    db_path: &Path,
    entity: &str,
    entity_key: &str,
    payload: &T,
    clock: &HlcClock,
    now_ms: i64,
) -> Result<SyncChange, SyncError> {
    let stamp = clock.tick(now_ms);
    let hlc_str = stamp.to_string();
    let payload_json = serde_json::to_string(payload)?;
    let db = Database::open(db_path)?;
    db.connection().execute(
        "INSERT INTO change_log (entity, entity_key, payload_json, hlc, device_id)
         VALUES (?1, ?2, ?3, ?4, ?5)",
        rusqlite::params![entity, entity_key, payload_json, hlc_str, clock.device_id()],
    )?;
    Ok(SyncChange {
        entity: entity.to_string(),
        entity_key: entity_key.to_string(),
        payload_json,
        hlc: hlc_str,
        device_id: clock.device_id().to_string(),
    })
}

pub fn changes_since(
    db_path: &Path,
    since_hlc: Option<&str>,
) -> Result<Vec<SyncChange>, SyncError> {
    let db = Database::open(db_path)?;
    let mut stmt = match since_hlc.filter(|s| !s.is_empty()) {
        Some(_) => db.connection().prepare(
            "SELECT entity, entity_key, payload_json, hlc, device_id
             FROM change_log
             WHERE hlc > ?1
             ORDER BY hlc ASC, seq ASC",
        )?,
        None => db.connection().prepare(
            "SELECT entity, entity_key, payload_json, hlc, device_id
             FROM change_log
             ORDER BY hlc ASC, seq ASC",
        )?,
    };

    let map_row = |row: &rusqlite::Row<'_>| {
        Ok(SyncChange {
            entity: row.get(0)?,
            entity_key: row.get(1)?,
            payload_json: row.get(2)?,
            hlc: row.get(3)?,
            device_id: row.get(4)?,
        })
    };

    let rows = match since_hlc.filter(|s| !s.is_empty()) {
        Some(since) => stmt
            .query_map([since], map_row)?
            .collect::<Result<Vec<_>, _>>()?,
        None => stmt
            .query_map([], map_row)?
            .collect::<Result<Vec<_>, _>>()?,
    };
    Ok(rows)
}

/// Applies remote sync changes deterministically using LWW by HLC per `(entity, entity_key)`.
/// `history` records are append-only and deduplicated by `entity_key` (`device_id:id`).
pub fn apply_remote_changes(
    db_path: &Path,
    changes: &[SyncChange],
    clock: &HlcClock,
    now_ms: i64,
) -> Result<MergeReport, SyncError> {
    let mut ordered = changes.to_vec();
    ordered.sort_by(|a, b| {
        let ha = Hlc::from_str(&a.hlc).ok();
        let hb = Hlc::from_str(&b.hlc).ok();
        ha.cmp(&hb).then_with(|| a.hlc.cmp(&b.hlc))
    });

    let db = Database::open(db_path)?;
    let conn = db.connection();
    let mut report = MergeReport::default();

    for ch in ordered {
        let remote_hlc = Hlc::from_str(&ch.hlc).map_err(SyncError::Invalid)?;
        clock.receive(now_ms, &remote_hlc);

        if report
            .latest_hlc
            .as_deref()
            .and_then(|s| Hlc::from_str(s).ok())
            .is_none_or(|cur| remote_hlc > cur)
        {
            report.latest_hlc = Some(ch.hlc.clone());
        }

        if ch.entity == "history" {
            let exists: Option<i64> = conn
                .query_row(
                    "SELECT 1 FROM change_log WHERE entity = 'history' AND entity_key = ?1 LIMIT 1",
                    [&ch.entity_key],
                    |r| r.get(0),
                )
                .optional()?;
            if exists.is_some() {
                report.skipped_duplicate += 1;
                continue;
            }
            apply_history(conn, &ch.payload_json)?;
            insert_log(conn, &ch)?;
            report.applied += 1;
            continue;
        }

        // LWW check against highest HLC recorded locally for (entity, entity_key).
        let current_hlc_raw: Option<String> = conn
            .query_row(
                "SELECT MAX(hlc) FROM change_log WHERE entity = ?1 AND entity_key = ?2",
                rusqlite::params![ch.entity, ch.entity_key],
                |r| r.get(0),
            )
            .optional()?
            .flatten();

        if let Some(ref cur_raw) = current_hlc_raw {
            if let Ok(cur_hlc) = Hlc::from_str(cur_raw) {
                if remote_hlc == cur_hlc {
                    report.skipped_duplicate += 1;
                    continue;
                }
                if remote_hlc < cur_hlc {
                    report.skipped_stale += 1;
                    continue;
                }
            }
        }

        match ch.entity.as_str() {
            "category" => apply_category(conn, &ch.payload_json)?,
            "library_entry" => apply_library_entry(conn, &ch.payload_json)?,
            "progress" => apply_progress(conn, &ch.payload_json)?,
            "skip_mark" => apply_skip_mark(conn, &ch.payload_json)?,
            _ => {
                report.skipped_stale += 1;
                continue;
            }
        }
        insert_log(conn, &ch)?;
        report.applied += 1;
    }

    Ok(report)
}

fn insert_log(conn: &Connection, ch: &SyncChange) -> Result<(), SyncError> {
    conn.execute(
        "INSERT INTO change_log (entity, entity_key, payload_json, hlc, device_id)
         VALUES (?1, ?2, ?3, ?4, ?5)",
        rusqlite::params![
            ch.entity,
            ch.entity_key,
            ch.payload_json,
            ch.hlc,
            ch.device_id
        ],
    )?;
    Ok(())
}

fn upsert_media(conn: &Connection, media: &MediaRef, ts: i64) -> Result<i64, SyncError> {
    conn.execute(
        "INSERT INTO media (source_id, remote_id, kind, title, cover_url, url, updated_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)
         ON CONFLICT(source_id, remote_id) DO UPDATE SET
           title = excluded.title,
           cover_url = COALESCE(excluded.cover_url, media.cover_url),
           url = excluded.url,
           updated_at = MAX(media.updated_at, excluded.updated_at)",
        rusqlite::params![
            media.source_id,
            media.id,
            media.kind.as_str(),
            media.title,
            media.cover_url,
            media.url,
            ts
        ],
    )?;
    let id = conn.query_row(
        "SELECT id FROM media WHERE source_id = ?1 AND remote_id = ?2",
        rusqlite::params![media.source_id, media.id],
        |r| r.get(0),
    )?;
    Ok(id)
}

fn upsert_episode(conn: &Connection, media_id: i64, ep: &Episode) -> Result<i64, SyncError> {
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
    )?;
    let id = conn.query_row(
        "SELECT id FROM episode WHERE media_id = ?1 AND remote_id = ?2",
        rusqlite::params![media_id, ep.id],
        |r| r.get(0),
    )?;
    Ok(id)
}

fn apply_category(conn: &Connection, raw: &str) -> Result<(), SyncError> {
    let p: CategoryPayload = serde_json::from_str(raw)?;
    if p.name.trim().eq_ignore_ascii_case("favorit") {
        return Ok(());
    }
    if p.deleted {
        conn.execute(
            "DELETE FROM category WHERE kind = ?1 AND name = ?2",
            rusqlite::params![p.kind, p.name],
        )?;
    } else {
        conn.execute(
            "INSERT INTO category (kind, name, sort_order)
             VALUES (?1, ?2, ?3)
             ON CONFLICT(kind, name) DO UPDATE SET sort_order = excluded.sort_order",
            rusqlite::params![p.kind, p.name, p.sort_order],
        )?;
    }
    Ok(())
}

fn apply_library_entry(conn: &Connection, raw: &str) -> Result<(), SyncError> {
    let p: LibraryEntryPayload = serde_json::from_str(raw)?;
    let mid = upsert_media(conn, &p.media, p.added_at)?;
    if p.deleted {
        conn.execute("DELETE FROM library_entry WHERE media_id = ?1", [mid])?;
        return Ok(());
    }
    conn.execute(
        "INSERT INTO library_entry (media_id, added_at, last_watched_at)
         VALUES (?1, ?2, ?3)
         ON CONFLICT(media_id) DO UPDATE SET
           added_at = MIN(library_entry.added_at, excluded.added_at),
           last_watched_at = COALESCE(excluded.last_watched_at, library_entry.last_watched_at)",
        rusqlite::params![mid, p.added_at, p.last_watched_at],
    )?;
    conn.execute("DELETE FROM library_category WHERE media_id = ?1", [mid])?;
    for name in p.category_names {
        let trimmed = name.trim();
        if trimmed.is_empty() || trimmed.eq_ignore_ascii_case("favorit") {
            continue;
        }
        conn.execute(
            "INSERT OR IGNORE INTO category (kind, name, sort_order) VALUES (?1, ?2, 0)",
            rusqlite::params![p.media.kind.as_str(), trimmed],
        )?;
        let cid: i64 = conn.query_row(
            "SELECT id FROM category WHERE kind = ?1 AND name = ?2",
            rusqlite::params![p.media.kind.as_str(), trimmed],
            |r| r.get(0),
        )?;
        conn.execute(
            "INSERT OR IGNORE INTO library_category (media_id, category_id) VALUES (?1, ?2)",
            rusqlite::params![mid, cid],
        )?;
    }
    Ok(())
}

fn apply_progress(conn: &Connection, raw: &str) -> Result<(), SyncError> {
    let p: ProgressPayload = serde_json::from_str(raw)?;
    let mid = upsert_media(conn, &p.media, p.updated_at)?;
    let eid = upsert_episode(conn, mid, &p.episode)?;
    conn.execute(
        "INSERT INTO progress (episode_id, position_ms, duration_ms, completed, updated_at)
         VALUES (?1, ?2, ?3, ?4, ?5)
         ON CONFLICT(episode_id) DO UPDATE SET
           position_ms = excluded.position_ms,
           duration_ms = excluded.duration_ms,
           completed = excluded.completed,
           updated_at = excluded.updated_at",
        rusqlite::params![
            eid,
            p.position_ms,
            p.duration_ms,
            i32::from(p.completed),
            p.updated_at
        ],
    )?;
    conn.execute(
        "UPDATE library_entry SET last_watched_at = MAX(COALESCE(last_watched_at, 0), ?2)
         WHERE media_id = ?1",
        rusqlite::params![mid, p.updated_at],
    )?;
    Ok(())
}

fn apply_skip_mark(conn: &Connection, raw: &str) -> Result<(), SyncError> {
    let p: SkipMarkPayload = serde_json::from_str(raw)?;
    let mid: Option<i64> = conn
        .query_row(
            "SELECT id FROM media WHERE source_id = ?1 AND remote_id = ?2",
            rusqlite::params![p.source_id, p.remote_id],
            |r| r.get(0),
        )
        .optional()?;
    let Some(mid) = mid else {
        return Ok(());
    };
    conn.execute(
        "INSERT INTO skip_mark (media_id, intro_start_ms, intro_end_ms, outro_start_ms, updated_at)
         VALUES (?1, ?2, ?3, ?4, ?5)
         ON CONFLICT(media_id) DO UPDATE SET
           intro_start_ms = excluded.intro_start_ms,
           intro_end_ms = excluded.intro_end_ms,
           outro_start_ms = excluded.outro_start_ms,
           updated_at = excluded.updated_at",
        rusqlite::params![
            mid,
            p.intro_start_ms,
            p.intro_end_ms,
            p.outro_start_ms,
            p.updated_at
        ],
    )?;
    Ok(())
}

fn apply_history(conn: &Connection, raw: &str) -> Result<(), SyncError> {
    let p: HistoryPayload = serde_json::from_str(raw)?;
    let mid = upsert_media(conn, &p.media, p.watched_at)?;
    let eid = upsert_episode(conn, mid, &p.episode)?;
    conn.execute(
        "INSERT INTO history (media_id, episode_id, position_ms, watched_at, device_id)
         VALUES (?1, ?2, ?3, ?4, ?5)",
        rusqlite::params![mid, eid, p.position_ms, p.watched_at, p.device_id],
    )?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use lumen_model::MediaKind;
    use tempfile::TempDir;

    use super::*;

    fn sample_media() -> MediaRef {
        MediaRef {
            source_id: "otakudesu".to_string(),
            id: "youjo-senki-s2".to_string(),
            kind: MediaKind::Anime,
            title: "Youjo Senki Season 2".to_string(),
            cover_url: None,
            url: "https://otakudesu.blog/anime/youjo-senki-s2/".to_string(),
            duration: None,
        }
    }

    fn sample_ep() -> Episode {
        Episode {
            id: "ep-1".to_string(),
            number: 1.0,
            title: Some("Episode 1".to_string()),
            released_at: None,
        }
    }

    #[test]
    fn concurrent_edits_with_skewed_clocks_converge_deterministically() {
        let tmp = TempDir::new().expect("tmp");
        let db_a = tmp.path().join("a.db");
        let db_b = tmp.path().join("b.db");
        let _ = Database::open(&db_a).expect("open a");
        let _ = Database::open(&db_b).expect("open b");

        // Device A has its wall clock 10 minutes behind Device B.
        let clock_a = HlcClock::new("dev-a-phone");
        let clock_b = HlcClock::new("dev-b-pc");
        let t_base = 1_700_000_000_000i64;
        let t_skewed_behind = t_base - 600_000;

        let media = sample_media();
        let ep = sample_ep();

        // Both devices edit the exact same progress entity concurrently!
        let p_a = ProgressPayload {
            media: media.clone(),
            episode: ep.clone(),
            position_ms: 120_000,
            duration_ms: 1_440_000,
            completed: false,
            updated_at: t_skewed_behind,
        };
        let p_b = ProgressPayload {
            media: media.clone(),
            episode: ep.clone(),
            position_ms: 540_000,
            duration_ms: 1_440_000,
            completed: false,
            updated_at: t_base,
        };

        let ch_a = record_change(
            &db_a,
            "progress",
            "otakudesu:youjo-senki-s2:ep-1",
            &p_a,
            &clock_a,
            t_skewed_behind,
        )
        .expect("rec a");
        let ch_b = record_change(
            &db_b,
            "progress",
            "otakudesu:youjo-senki-s2:ep-1",
            &p_b,
            &clock_b,
            t_base,
        )
        .expect("rec b");

        // Also test exact same physical_ms tie-breaker (device_id lexical order decides deterministically!).
        let lib_a = LibraryEntryPayload {
            media: media.clone(),
            added_at: t_base,
            last_watched_at: None,
            category_names: vec!["Dari HP".to_string()],
            deleted: false,
        };
        let lib_b = LibraryEntryPayload {
            media: media.clone(),
            added_at: t_base,
            last_watched_at: None,
            category_names: vec!["Dari PC".to_string()],
            deleted: false,
        };
        let clock_tie_a = HlcClock::new("alpha");
        let clock_tie_b = HlcClock::new("zeta");
        let l_a = record_change(
            &db_a,
            "library_entry",
            "otakudesu:youjo-senki-s2",
            &lib_a,
            &clock_tie_a,
            t_base + 5000,
        )
        .expect("la");
        let l_b = record_change(
            &db_b,
            "library_entry",
            "otakudesu:youjo-senki-s2",
            &lib_b,
            &clock_tie_b,
            t_base + 5000,
        )
        .expect("lb");

        // Apply each peer's changes in opposite orders to fresh DBs D1 (A then B) and D2 (B then A).
        let db1 = tmp.path().join("d1.db");
        let db2 = tmp.path().join("d2.db");
        let c1 = HlcClock::new("node-1");
        let c2 = HlcClock::new("node-2");

        apply_remote_changes(&db1, &[ch_a.clone(), l_a.clone()], &c1, t_base).expect("d1 step 1");
        apply_remote_changes(&db1, &[ch_b.clone(), l_b.clone()], &c1, t_base).expect("d1 step 2");

        apply_remote_changes(&db2, &[ch_b, l_b], &c2, t_skewed_behind).expect("d2 step 1");
        apply_remote_changes(&db2, &[ch_a, l_a], &c2, t_skewed_behind).expect("d2 step 2");

        let read_state = |p: &Path| -> (i64, Vec<String>) {
            let db = Database::open(p).expect("db");
            let pos: i64 = db
                .connection()
                .query_row("SELECT position_ms FROM progress LIMIT 1", [], |r| r.get(0))
                .expect("pos");
            let mut stmt = db
                .connection()
                .prepare("SELECT c.name FROM category c INNER JOIN library_category lc ON lc.category_id = c.id ORDER BY c.name")
                .expect("stmt");
            let cats = stmt
                .query_map([], |r| r.get(0))
                .expect("map")
                .collect::<Result<Vec<String>, _>>()
                .expect("cats");
            (pos, cats)
        };

        let s1 = read_state(&db1);
        let s2 = read_state(&db2);
        assert_eq!(
            s1, s2,
            "merges in different orders must converge identically"
        );
        assert_eq!(s1.0, 540_000);
        assert_eq!(s1.1, vec!["Dari PC".to_string()]); // "zeta" > "alpha" tie-breaker!

        // After device A receives B's HLC, A's next tick advances strictly past B even though A's wall clock is still behind!
        let next_a = clock_a.tick(t_skewed_behind + 1000);
        let received_a = clock_a.receive(
            t_skewed_behind + 1000,
            &Hlc::from_str(&changes_since(&db_b, None).expect("ch")[0].hlc).expect("parse"),
        );
        assert!(received_a.physical_ms >= t_base);
        let after_sync_a = clock_a.tick(t_skewed_behind + 2000);
        assert!(after_sync_a > received_a);
        assert!(after_sync_a > next_a);
    }

    #[test]
    fn history_is_append_only_and_deduplicated_across_repeated_syncs() {
        let tmp = TempDir::new().expect("tmp");
        let db_path = tmp.path().join("hist.db");
        let _ = Database::open(&db_path).expect("db");
        let clock = HlcClock::new("pc");

        let h1 = HistoryPayload {
            media: sample_media(),
            episode: sample_ep(),
            position_ms: 100_000,
            watched_at: 1000,
            device_id: "phone".to_string(),
        };
        let change = SyncChange {
            entity: "history".to_string(),
            entity_key: "phone:42".to_string(),
            payload_json: serde_json::to_string(&h1).expect("json"),
            hlc: Hlc::new(1000, 0, "phone").to_string(),
            device_id: "phone".to_string(),
        };

        let r1 = apply_remote_changes(&db_path, std::slice::from_ref(&change), &clock, 2000)
            .expect("r1");
        let r2 = apply_remote_changes(&db_path, &[change], &clock, 3000).expect("r2");
        assert_eq!(r1.applied, 1);
        assert_eq!(r2.applied, 0);
        assert_eq!(r2.skipped_duplicate, 1);

        let db = Database::open(&db_path).expect("db");
        let count: i64 = db
            .connection()
            .query_row("SELECT COUNT(*) FROM history", [], |r| r.get(0))
            .expect("count");
        assert_eq!(count, 1);
    }
}
