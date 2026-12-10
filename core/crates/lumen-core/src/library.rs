use std::collections::{HashMap, HashSet};
use std::path::Path;
use std::time::{SystemTime, UNIX_EPOCH};

use lumen_db::Database;
use lumen_model::{Episode, MediaDetails, MediaKind, MediaRef};
use rusqlite::OptionalExtension;
use serde::{Deserialize, Serialize};

use crate::extensions::CoreError;

const RESERVED_FAVORITE_NAME: &str = "favorit";

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum LibrarySort {
    Name,
    Added,
    Watched,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DownloadFilter {
    All,
    Downloaded,
    NotDownloaded,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum CategoryFilter {
    All,
    Favorit,
    Category(i64),
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CategoryRecord {
    pub id: i64,
    pub kind: MediaKind,
    pub name: String,
    pub sort_order: i64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct LibraryItem {
    pub media_id: i64,
    pub media: MediaRef,
    pub added_at: i64,
    pub last_watched_at: Option<i64>,
    pub category_ids: Vec<i64>,
    pub downloaded_count: u32,
    pub progress_percent: Option<u8>,
    pub last_episode_number: Option<f32>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct LibraryView {
    pub items: Vec<LibraryItem>,
    pub categories: Vec<CategoryRecord>,
    pub has_virtual_favorites: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ContinueWatchingItem {
    pub media: MediaRef,
    pub episode_id: String,
    pub episode_number: f32,
    pub position_ms: i64,
    pub duration_ms: i64,
    pub progress_percent: u8,
    pub updated_at: i64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct HistoryEntry {
    pub id: i64,
    pub media: MediaRef,
    pub episode_remote_id: String,
    pub episode_number: f32,
    pub episode_title: Option<String>,
    pub position_ms: i64,
    pub watched_at: i64,
}

#[derive(Debug, Clone, PartialEq)]
pub struct CachedMediaBundle {
    pub details: Option<MediaDetails>,
    pub episodes: Vec<Episode>,
    pub in_library: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct EpisodeProgress {
    pub episode_id: String,
    pub position_ms: i64,
    pub duration_ms: i64,
    pub progress_percent: u8,
    pub completed: bool,
}

pub fn parse_kind(raw: &str) -> MediaKind {
    match raw {
        "film" => MediaKind::Film,
        "video" => MediaKind::Video,
        _ => MediaKind::Anime,
    }
}

pub fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

pub fn upsert_media(
    db_path: &Path,
    media: &MediaRef,
    details: Option<&MediaDetails>,
) -> Result<i64, CoreError> {
    let db = Database::open(db_path)?;
    let details_json = details.and_then(|d| serde_json::to_string(d).ok());
    let duration = media
        .duration
        .as_deref()
        .or_else(|| details.and_then(|d| d.duration.as_deref()))
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let ts = now_ms();
    db.connection().execute(
        "INSERT INTO media (source_id, remote_id, kind, title, cover_url, url, duration, details_json, updated_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)
         ON CONFLICT(source_id, remote_id) DO UPDATE SET
           kind = excluded.kind,
           title = excluded.title,
           cover_url = COALESCE(excluded.cover_url, media.cover_url),
           url = excluded.url,
           duration = COALESCE(excluded.duration, media.duration),
           details_json = COALESCE(excluded.details_json, media.details_json),
           updated_at = excluded.updated_at",
        rusqlite::params![
            media.source_id,
            media.id,
            media.kind.as_str(),
            media.title,
            media.cover_url,
            media.url,
            duration,
            details_json,
            ts,
        ],
    )?;
    let media_id: i64 = db.connection().query_row(
        "SELECT id FROM media WHERE source_id = ?1 AND remote_id = ?2",
        rusqlite::params![media.source_id, media.id],
        |row| row.get(0),
    )?;
    Ok(media_id)
}

pub fn upsert_episodes(
    db_path: &Path,
    media_id: i64,
    episodes: &[Episode],
) -> Result<(), CoreError> {
    let db = Database::open(db_path)?;
    let mut stmt = db.connection().prepare(
        "INSERT INTO episode (media_id, remote_id, number, title, released_at)
         VALUES (?1, ?2, ?3, ?4, ?5)
         ON CONFLICT(media_id, remote_id) DO UPDATE SET
           number = excluded.number,
           title = COALESCE(excluded.title, episode.title),
           released_at = COALESCE(excluded.released_at, episode.released_at)",
    )?;
    for ep in episodes {
        stmt.execute(rusqlite::params![
            media_id,
            ep.id,
            ep.number as f64,
            ep.title,
            ep.released_at,
        ])?;
    }
    Ok(())
}

pub fn cache_episodes_for_media(
    db_path: &Path,
    source_id: &str,
    remote_id: &str,
    episodes: &[Episode],
) -> Result<(), CoreError> {
    if episodes.is_empty() {
        return Ok(());
    }
    let db = Database::open(db_path)?;
    let media_id: Option<i64> = db
        .connection()
        .query_row(
            "SELECT id FROM media WHERE source_id = ?1 AND remote_id = ?2",
            rusqlite::params![source_id, remote_id],
            |r| r.get(0),
        )
        .optional()?;
    drop(db);
    if let Some(mid) = media_id {
        upsert_episodes(db_path, mid, episodes)?;
    }
    Ok(())
}

pub fn list_library_keys(db_path: &Path) -> Result<Vec<String>, CoreError> {
    let db = Database::open(db_path)?;
    let mut stmt = db.connection().prepare(
        "SELECT m.source_id, m.remote_id
         FROM library_entry le
         INNER JOIN media m ON m.id = le.media_id",
    )?;
    let keys = stmt
        .query_map([], |r| {
            let src: String = r.get(0)?;
            let id: String = r.get(1)?;
            Ok(format!("{src}:{id}"))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    Ok(keys)
}

pub fn get_cached_media_bundle(
    db_path: &Path,
    source_id: &str,
    remote_id: &str,
) -> Result<CachedMediaBundle, CoreError> {
    let db = Database::open(db_path)?;
    let row: Option<(i64, MediaRef, Option<String>, bool)> = db
        .connection()
        .query_row(
            "SELECT m.id, m.source_id, m.remote_id, m.kind, m.title, m.cover_url, m.url, m.duration,
                    m.details_json,
                    EXISTS(SELECT 1 FROM library_entry le WHERE le.media_id = m.id) AS in_lib
             FROM media m
             WHERE m.source_id = ?1 AND m.remote_id = ?2",
            rusqlite::params![source_id, remote_id],
            |r| {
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
                        duration: r.get(7)?,
                    },
                    r.get::<_, Option<String>>(8)?,
                    r.get::<_, i64>(9)? != 0,
                ))
            },
        )
        .optional()?;

    let Some((media_id, media_ref, details_json, in_library)) = row else {
        return Ok(CachedMediaBundle {
            details: None,
            episodes: Vec::new(),
            in_library: false,
        });
    };

    let mut details = details_json
        .as_deref()
        .and_then(|raw| serde_json::from_str::<MediaDetails>(raw).ok());
    if details.is_none() && in_library {
        details = Some(MediaDetails {
            reference: media_ref,
            synopsis: None,
            genres: Vec::new(),
            status: None,
            year: None,
            rating: None,
            duration: None,
            uploader: None,
            schedule_hint: None,
        });
    }

    let mut stmt = db.connection().prepare(
        "SELECT remote_id, number, title, released_at
         FROM episode
         WHERE media_id = ?1
         ORDER BY number ASC, id ASC",
    )?;
    let episodes = stmt
        .query_map([media_id], |r| {
            Ok(Episode {
                id: r.get(0)?,
                number: r.get::<_, f64>(1)? as f32,
                title: r.get(2)?,
                released_at: r.get(3)?,
            })
        })?
        .collect::<Result<Vec<_>, _>>()?;

    Ok(CachedMediaBundle {
        details,
        episodes,
        in_library,
    })
}

pub fn list_categories(db_path: &Path, kind: MediaKind) -> Result<Vec<CategoryRecord>, CoreError> {
    let db = Database::open(db_path)?;
    let mut stmt = db.connection().prepare(
        "SELECT id, kind, name, sort_order FROM category WHERE kind = ?1 ORDER BY sort_order ASC, name ASC",
    )?;
    let rows = stmt
        .query_map([kind.as_str()], |row| {
            let k: String = row.get(1)?;
            Ok(CategoryRecord {
                id: row.get(0)?,
                kind: parse_kind(&k),
                name: row.get(2)?,
                sort_order: row.get(3)?,
            })
        })?
        .collect::<Result<Vec<_>, _>>()?;
    Ok(rows)
}

pub fn create_category(
    db_path: &Path,
    kind: MediaKind,
    name: &str,
) -> Result<CategoryRecord, CoreError> {
    let clean = validate_category_name(name)?;
    let db = Database::open(db_path)?;
    let next_order: i64 = db.connection().query_row(
        "SELECT COALESCE(MAX(sort_order), -1) + 1 FROM category WHERE kind = ?1",
        [kind.as_str()],
        |row| row.get(0),
    )?;
    db.connection().execute(
        "INSERT INTO category (kind, name, sort_order) VALUES (?1, ?2, ?3)",
        rusqlite::params![kind.as_str(), clean, next_order],
    )?;
    let id = db.connection().last_insert_rowid();
    Ok(CategoryRecord {
        id,
        kind,
        name: clean,
        sort_order: next_order,
    })
}

pub fn rename_category(db_path: &Path, category_id: i64, new_name: &str) -> Result<(), CoreError> {
    let clean = validate_category_name(new_name)?;
    let db = Database::open(db_path)?;
    let changed = db.connection().execute(
        "UPDATE category SET name = ?1 WHERE id = ?2",
        rusqlite::params![clean, category_id],
    )?;
    if changed == 0 {
        return Err(CoreError::Message("kategori tidak ditemukan".to_string()));
    }
    Ok(())
}

pub fn delete_category(db_path: &Path, category_id: i64) -> Result<(), CoreError> {
    let db = Database::open(db_path)?;
    db.connection()
        .execute("DELETE FROM category WHERE id = ?1", [category_id])?;
    Ok(())
}

pub fn reorder_categories(
    db_path: &Path,
    kind: MediaKind,
    ordered_ids: &[i64],
) -> Result<(), CoreError> {
    let mut db = Database::open(db_path)?;
    let tx = db.connection().unchecked_transaction()?;
    for (idx, cid) in ordered_ids.iter().enumerate() {
        tx.execute(
            "UPDATE category SET sort_order = ?1 WHERE id = ?2 AND kind = ?3",
            rusqlite::params![idx as i64, cid, kind.as_str()],
        )?;
    }
    tx.commit()?;
    let _ = &mut db;
    Ok(())
}

pub fn add_to_library(
    db_path: &Path,
    media: &MediaRef,
    category_ids: &[i64],
) -> Result<i64, CoreError> {
    let media_id = upsert_media(db_path, media, None)?;
    let db = Database::open(db_path)?;
    validate_category_ids_for_kind(db.connection(), media.kind, category_ids)?;
    let ts = now_ms();
    db.connection().execute(
        "INSERT INTO library_entry (media_id, added_at) VALUES (?1, ?2)
         ON CONFLICT(media_id) DO NOTHING",
        rusqlite::params![media_id, ts],
    )?;
    replace_media_categories(db.connection(), media_id, category_ids)?;
    Ok(media_id)
}

pub fn set_media_categories(
    db_path: &Path,
    source_id: &str,
    remote_id: &str,
    category_ids: &[i64],
) -> Result<(), CoreError> {
    let db = Database::open(db_path)?;
    let row: Option<(i64, String)> = db
        .connection()
        .query_row(
            "SELECT m.id, m.kind FROM media m
             INNER JOIN library_entry le ON le.media_id = m.id
             WHERE m.source_id = ?1 AND m.remote_id = ?2",
            rusqlite::params![source_id, remote_id],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )
        .optional()?;
    let (media_id, kind_str) =
        row.ok_or_else(|| CoreError::Message("judul belum ada di Library".to_string()))?;
    validate_category_ids_for_kind(db.connection(), parse_kind(&kind_str), category_ids)?;
    replace_media_categories(db.connection(), media_id, category_ids)?;
    Ok(())
}

pub fn remove_from_library(
    db_path: &Path,
    source_id: &str,
    remote_id: &str,
    delete_files: bool,
) -> Result<(), CoreError> {
    let db = Database::open(db_path)?;
    let media_id: Option<i64> = db
        .connection()
        .query_row(
            "SELECT id FROM media WHERE source_id = ?1 AND remote_id = ?2",
            rusqlite::params![source_id, remote_id],
            |r| r.get(0),
        )
        .optional()?;
    let Some(mid) = media_id else {
        return Ok(());
    };
    if delete_files {
        let mut stmt = db.connection().prepare(
            "SELECT d.path FROM download d
             INNER JOIN episode e ON e.id = d.episode_id
             WHERE e.media_id = ?1 AND d.path IS NOT NULL",
        )?;
        let paths: Vec<String> = stmt
            .query_map([mid], |r| r.get(0))?
            .filter_map(Result::ok)
            .collect();
        for p in paths {
            lumen_download::remove_download_artifact(Path::new(&p));
        }
        db.connection().execute(
            "DELETE FROM download WHERE episode_id IN (SELECT id FROM episode WHERE media_id = ?1)",
            [mid],
        )?;
    }
    db.connection()
        .execute("DELETE FROM library_entry WHERE media_id = ?1", [mid])?;
    Ok(())
}

pub fn get_media_library_categories(
    db_path: &Path,
    source_id: &str,
    remote_id: &str,
) -> Result<Option<Vec<i64>>, CoreError> {
    let db = Database::open(db_path)?;
    let media_id: Option<i64> = db
        .connection()
        .query_row(
            "SELECT m.id FROM media m
             INNER JOIN library_entry le ON le.media_id = m.id
             WHERE m.source_id = ?1 AND m.remote_id = ?2",
            rusqlite::params![source_id, remote_id],
            |r| r.get(0),
        )
        .optional()?;
    let Some(mid) = media_id else {
        return Ok(None);
    };
    let mut stmt = db.connection().prepare(
        "SELECT category_id FROM library_category WHERE media_id = ?1 ORDER BY category_id",
    )?;
    let cats = stmt
        .query_map([mid], |r| r.get(0))?
        .collect::<Result<Vec<i64>, _>>()?;
    Ok(Some(cats))
}

pub fn query_library(
    db_path: &Path,
    kind: MediaKind,
    category_filter: &CategoryFilter,
    sort: LibrarySort,
    download_filter: DownloadFilter,
    source_filter: Option<&str>,
) -> Result<LibraryView, CoreError> {
    let mut categories = list_categories(db_path, kind)?;
    let db = Database::open(db_path)?;

    let mut stmt = db.connection().prepare(
        "SELECT m.id, m.source_id, m.remote_id, m.kind, m.title, m.cover_url, m.url, m.duration,
                le.added_at, le.last_watched_at,
                (SELECT COUNT(*) FROM download d
                 INNER JOIN episode e ON e.id = d.episode_id
                 WHERE e.media_id = m.id AND d.state = 'done') AS dl_count
         FROM library_entry le
         INNER JOIN media m ON m.id = le.media_id
         WHERE m.kind = ?1",
    )?;

    let raw_rows = stmt
        .query_map([kind.as_str()], |row| {
            let k: String = row.get(3)?;
            Ok((
                row.get::<_, i64>(0)?,
                MediaRef {
                    source_id: row.get(1)?,
                    id: row.get(2)?,
                    kind: parse_kind(&k),
                    title: row.get(4)?,
                    cover_url: row.get(5)?,
                    url: row.get(6)?,
                    duration: row.get(7)?,
                },
                row.get::<_, i64>(8)?,
                row.get::<_, Option<i64>>(9)?,
                row.get::<_, u32>(10)?,
            ))
        })?
        .collect::<Result<Vec<_>, _>>()?;

    let mut cat_map: HashMap<i64, Vec<i64>> = HashMap::new();
    {
        let mut cstmt = db.connection().prepare(
            "SELECT lc.media_id, lc.category_id
             FROM library_category lc
             INNER JOIN media m ON m.id = lc.media_id
             WHERE m.kind = ?1",
        )?;
        let pairs = cstmt
            .query_map([kind.as_str()], |r| {
                Ok((r.get::<_, i64>(0)?, r.get::<_, i64>(1)?))
            })?
            .collect::<Result<Vec<_>, _>>()?;
        for (mid, cid) in pairs {
            cat_map.entry(mid).or_default().push(cid);
        }
    }

    let active_source = source_filter
        .map(str::trim)
        .filter(|s| !s.is_empty() && *s != "all");
    let has_item_filter = active_source.is_some() || download_filter != DownloadFilter::All;

    let mut has_virtual_favorites = false;
    let mut populated_cat_ids: HashSet<i64> = HashSet::new();
    let mut items = Vec::new();
    for (media_id, media, added_at, last_watched_at, downloaded_count) in raw_rows {
        let cat_ids = cat_map.remove(&media_id).unwrap_or_default();
        let matches_dl = match download_filter {
            DownloadFilter::All => true,
            DownloadFilter::Downloaded => downloaded_count > 0,
            DownloadFilter::NotDownloaded => downloaded_count == 0,
        };
        if !matches_dl {
            continue;
        }
        if let Some(src) = active_source {
            if media.source_id != src {
                continue;
            }
        }
        if cat_ids.is_empty() {
            has_virtual_favorites = true;
        } else {
            for &cid in &cat_ids {
                populated_cat_ids.insert(cid);
            }
        }
        let matches_cat = match category_filter {
            CategoryFilter::All => true,
            CategoryFilter::Favorit => cat_ids.is_empty(),
            CategoryFilter::Category(cid) => cat_ids.contains(cid),
        };
        if !matches_cat {
            continue;
        }
        let (progress_percent, last_episode_number) =
            latest_progress_for_media(db.connection(), media_id);
        items.push(LibraryItem {
            media_id,
            media,
            added_at,
            last_watched_at,
            category_ids: cat_ids,
            downloaded_count,
            progress_percent,
            last_episode_number,
        });
    }

    if has_item_filter {
        categories.retain(|c| populated_cat_ids.contains(&c.id));
    }

    match sort {
        LibrarySort::Name => items.sort_by(|a, b| {
            a.media
                .title
                .to_ascii_lowercase()
                .cmp(&b.media.title.to_ascii_lowercase())
        }),
        LibrarySort::Added => items.sort_by_key(|item| std::cmp::Reverse(item.added_at)),
        LibrarySort::Watched => {
            items.sort_by_key(|item| std::cmp::Reverse(item.last_watched_at.unwrap_or(0)))
        }
    }

    Ok(LibraryView {
        items,
        categories,
        has_virtual_favorites,
    })
}

pub fn continue_watching(
    db_path: &Path,
    kind: MediaKind,
) -> Result<Vec<ContinueWatchingItem>, CoreError> {
    let db = Database::open(db_path)?;
    let mut stmt = db.connection().prepare(
        "SELECT m.source_id, m.remote_id, m.kind, m.title, m.cover_url, m.url, m.duration,
                e.remote_id, e.number, p.position_ms, p.duration_ms, p.updated_at
         FROM progress p
         INNER JOIN episode e ON e.id = p.episode_id
         INNER JOIN media m ON m.id = e.media_id
         WHERE m.kind = ?1 AND p.completed = 0 AND p.position_ms > 0
         ORDER BY p.updated_at DESC
         LIMIT 15",
    )?;
    let rows = stmt
        .query_map([kind.as_str()], |row| {
            let k: String = row.get(2)?;
            let pos: i64 = row.get(9)?;
            let dur: i64 = row.get(10)?;
            let pct = if dur > 0 {
                ((pos * 100) / dur).clamp(0, 100) as u8
            } else {
                0
            };
            let stored_dur: Option<String> = row.get(6)?;
            Ok(ContinueWatchingItem {
                media: MediaRef {
                    source_id: row.get(0)?,
                    id: row.get(1)?,
                    kind: parse_kind(&k),
                    title: row.get(3)?,
                    cover_url: row.get(4)?,
                    url: row.get(5)?,
                    duration: stored_dur.or_else(|| format_duration_ms(dur)),
                },
                episode_id: row.get(7)?,
                episode_number: row.get::<_, f64>(8)? as f32,
                position_ms: pos,
                duration_ms: dur,
                progress_percent: pct,
                updated_at: row.get(11)?,
            })
        })?
        .collect::<Result<Vec<_>, _>>()?;
    Ok(rows)
}

pub fn get_media_episode_progress(
    db_path: &Path,
    source_id: &str,
    remote_id: &str,
) -> Result<Vec<EpisodeProgress>, CoreError> {
    let db = Database::open(db_path)?;
    let mut stmt = db.connection().prepare(
        "SELECT e.remote_id, p.position_ms, p.duration_ms, p.completed
         FROM progress p
         INNER JOIN episode e ON e.id = p.episode_id
         INNER JOIN media m ON m.id = e.media_id
         WHERE m.source_id = ?1 AND m.remote_id = ?2
         ORDER BY e.number ASC",
    )?;
    let rows = stmt
        .query_map(rusqlite::params![source_id, remote_id], |row| {
            let pos: i64 = row.get(1)?;
            let dur: i64 = row.get(2)?;
            let comp: i64 = row.get(3)?;
            let pct = if dur > 0 {
                ((pos * 100) / dur).clamp(0, 100) as u8
            } else {
                0
            };
            Ok(EpisodeProgress {
                episode_id: row.get(0)?,
                position_ms: pos,
                duration_ms: dur,
                progress_percent: pct,
                completed: comp != 0,
            })
        })?
        .collect::<Result<Vec<_>, _>>()?;
    Ok(rows)
}

pub fn local_history(
    db_path: &Path,
    kind: MediaKind,
    page: u32,
) -> Result<Vec<HistoryEntry>, CoreError> {
    let db = Database::open(db_path)?;
    let limit: i64 = 40;
    let offset: i64 = (page.saturating_sub(1) as i64) * limit;
    // Keep the underlying `history` table append-only for cross-device sync, but
    // surface only the latest entry per episode (anime) or per title (film/video)
    // so rewatches and mobile+PC sync move the item to the top instead of duplicating.
    let mut stmt = db.connection().prepare(
        "WITH ranked AS (
             SELECT h.id, h.media_id, h.episode_id, h.position_ms, h.watched_at,
                    ROW_NUMBER() OVER (
                        PARTITION BY CASE WHEN m.kind = 'anime' THEN h.episode_id ELSE h.media_id END
                        ORDER BY h.watched_at DESC, h.id DESC
                    ) AS rn
             FROM history h
             INNER JOIN media m ON m.id = h.media_id
             WHERE m.kind = ?1
         )
         SELECT r.id, m.source_id, m.remote_id, m.kind, m.title, m.cover_url, m.url, m.duration,
                e.remote_id, e.number, e.title, r.position_ms, r.watched_at,
                (SELECT p.duration_ms FROM progress p WHERE p.episode_id = e.id LIMIT 1) AS prog_dur_ms
         FROM ranked r
         INNER JOIN media m ON m.id = r.media_id
         INNER JOIN episode e ON e.id = r.episode_id
         WHERE r.rn = 1
         ORDER BY r.watched_at DESC, r.id DESC
         LIMIT ?2 OFFSET ?3",
    )?;
    let rows = stmt
        .query_map(rusqlite::params![kind.as_str(), limit, offset], |row| {
            let k: String = row.get(3)?;
            let stored_dur: Option<String> = row.get(7)?;
            let prog_dur_ms: Option<i64> = row.get(13)?;
            Ok(HistoryEntry {
                id: row.get(0)?,
                media: MediaRef {
                    source_id: row.get(1)?,
                    id: row.get(2)?,
                    kind: parse_kind(&k),
                    title: row.get(4)?,
                    cover_url: row.get(5)?,
                    url: row.get(6)?,
                    duration: stored_dur.or_else(|| prog_dur_ms.and_then(format_duration_ms)),
                },
                episode_remote_id: row.get(8)?,
                episode_number: row.get::<_, f64>(9)? as f32,
                episode_title: row.get(10)?,
                position_ms: row.get(11)?,
                watched_at: row.get(12)?,
            })
        })?
        .collect::<Result<Vec<_>, _>>()?;
    Ok(rows)
}

fn latest_progress_for_media(
    conn: &rusqlite::Connection,
    media_id: i64,
) -> (Option<u8>, Option<f32>) {
    conn.query_row(
        "SELECT p.position_ms, p.duration_ms, e.number
         FROM progress p
         INNER JOIN episode e ON e.id = p.episode_id
         WHERE e.media_id = ?1
         ORDER BY p.updated_at DESC
         LIMIT 1",
        [media_id],
        |row| {
            let pos: i64 = row.get(0)?;
            let dur: i64 = row.get(1)?;
            let num: f64 = row.get(2)?;
            let pct = if dur > 0 {
                ((pos * 100) / dur).clamp(0, 100) as u8
            } else {
                0
            };
            Ok((Some(pct), Some(num as f32)))
        },
    )
    .unwrap_or((None, None))
}

fn validate_category_name(name: &str) -> Result<String, CoreError> {
    let clean = name.trim();
    if clean.is_empty() {
        return Err(CoreError::Message(
            "nama kategori tidak boleh kosong".to_string(),
        ));
    }
    if clean.eq_ignore_ascii_case(RESERVED_FAVORITE_NAME) {
        return Err(CoreError::Message(
            "nama 'Favorit' dicadangkan untuk kategori sementara".to_string(),
        ));
    }
    Ok(clean.to_string())
}

fn validate_category_ids_for_kind(
    conn: &rusqlite::Connection,
    kind: MediaKind,
    category_ids: &[i64],
) -> Result<(), CoreError> {
    for &cid in category_ids {
        let cat_kind: Option<String> = conn
            .query_row("SELECT kind FROM category WHERE id = ?1", [cid], |r| {
                r.get(0)
            })
            .optional()?;
        match cat_kind {
            Some(k) if k == kind.as_str() => {}
            Some(_) => {
                return Err(CoreError::Message(
                    "kategori berasal dari jenis konten yang berbeda".to_string(),
                ));
            }
            None => {
                return Err(CoreError::Message(format!(
                    "kategori #{cid} tidak ditemukan"
                )));
            }
        }
    }
    Ok(())
}

fn replace_media_categories(
    conn: &rusqlite::Connection,
    media_id: i64,
    category_ids: &[i64],
) -> Result<(), CoreError> {
    conn.execute(
        "DELETE FROM library_category WHERE media_id = ?1",
        [media_id],
    )?;
    let mut stmt = conn.prepare(
        "INSERT OR IGNORE INTO library_category (media_id, category_id) VALUES (?1, ?2)",
    )?;
    for &cid in category_ids {
        stmt.execute(rusqlite::params![media_id, cid])?;
    }
    Ok(())
}

pub fn format_duration_ms(duration_ms: i64) -> Option<String> {
    if duration_ms <= 0 {
        return None;
    }
    let total_secs = (duration_ms / 1000).max(1);
    let hours = total_secs / 3600;
    let mins = (total_secs % 3600) / 60;
    let secs = total_secs % 60;
    if hours > 0 {
        Some(format!("{hours}:{mins:02}:{secs:02}"))
    } else {
        Some(format!("{mins}:{secs:02}"))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::TempDir;

    fn sample_media(id: &str, kind: MediaKind, title: &str) -> MediaRef {
        MediaRef {
            source_id: "otakudesu".to_string(),
            id: id.to_string(),
            kind,
            title: title.to_string(),
            cover_url: None,
            url: format!("https://example.test/{id}"),
            duration: None,
        }
    }

    #[test]
    fn enforces_all_category_and_virtual_favorite_rules() {
        let tmp = TempDir::new().expect("temp dir");
        let db_path = tmp.path().join("lumen.db");
        let _ = Database::open(&db_path).expect("init db");

        // 1. Nama "Favorit" ditolak (case-insensitive).
        assert!(create_category(&db_path, MediaKind::Anime, "Favorit").is_err());
        assert!(create_category(&db_path, MediaKind::Anime, " favorit ").is_err());
        assert!(create_category(&db_path, MediaKind::Anime, "FAVORIT").is_err());

        // 2. Kategori terpisah per jenis.
        let cat_ongoing =
            create_category(&db_path, MediaKind::Anime, "Lagi ditonton").expect("cat1");
        let cat_watchlist =
            create_category(&db_path, MediaKind::Anime, "Mau ditonton").expect("cat2");
        let cat_film = create_category(&db_path, MediaKind::Film, "Akhir pekan").expect("cat_film");

        assert_eq!(
            list_categories(&db_path, MediaKind::Anime)
                .expect("anime cats")
                .len(),
            2
        );
        assert_eq!(
            list_categories(&db_path, MediaKind::Film)
                .expect("film cats")
                .len(),
            1
        );
        assert!(list_categories(&db_path, MediaKind::Video)
            .expect("video cats")
            .is_empty());

        // Tidak boleh memakai kategori Film untuk judul Anime.
        let anime_a = sample_media("a1", MediaKind::Anime, "Sayonara Lara");
        assert!(add_to_library(&db_path, &anime_a, &[cat_film.id]).is_err());

        // 3. Favorit tidak tampil saat kosong.
        let empty_view = query_library(
            &db_path,
            MediaKind::Anime,
            &CategoryFilter::All,
            LibrarySort::Name,
            DownloadFilter::All,
            None,
        )
        .expect("empty view");
        assert!(!empty_view.has_virtual_favorites);

        // 4. Judul tanpa kategori -> tampil di Favorit sementara.
        add_to_library(&db_path, &anime_a, &[]).expect("add uncategorized");
        let fav_view = query_library(
            &db_path,
            MediaKind::Anime,
            &CategoryFilter::Favorit,
            LibrarySort::Name,
            DownloadFilter::All,
            None,
        )
        .expect("fav view");
        assert!(fav_view.has_virtual_favorites);
        assert_eq!(fav_view.items.len(), 1);
        assert_eq!(fav_view.items[0].media.id, "a1");

        // 5. Satu judul bisa berada di 2 kategori sekaligus, dan Favorit otomatis hilang saat kosong.
        set_media_categories(
            &db_path,
            "otakudesu",
            "a1",
            &[cat_ongoing.id, cat_watchlist.id],
        )
        .expect("assign 2 categories");
        let view_after = query_library(
            &db_path,
            MediaKind::Anime,
            &CategoryFilter::All,
            LibrarySort::Name,
            DownloadFilter::All,
            None,
        )
        .expect("view after");
        assert!(!view_after.has_virtual_favorites);
        assert_eq!(view_after.items[0].category_ids.len(), 2);

        let cat1_view = query_library(
            &db_path,
            MediaKind::Anime,
            &CategoryFilter::Category(cat_ongoing.id),
            LibrarySort::Name,
            DownloadFilter::All,
            None,
        )
        .expect("cat1 view");
        let cat2_view = query_library(
            &db_path,
            MediaKind::Anime,
            &CategoryFilter::Category(cat_watchlist.id),
            LibrarySort::Name,
            DownloadFilter::All,
            None,
        )
        .expect("cat2 view");
        assert_eq!(cat1_view.items.len(), 1);
        assert_eq!(cat2_view.items.len(), 1);
    }

    #[test]
    fn local_history_deduplicates_rewatches_and_cross_device_entries() {
        let tmp = TempDir::new().expect("temp dir");
        let db_path = tmp.path().join("lumen.db");

        let vid_a = MediaRef {
            source_id: "rule34video".to_string(),
            id: "v-1".to_string(),
            kind: MediaKind::Video,
            title: "Video A".to_string(),
            cover_url: None,
            url: "https://example.test/v-1".to_string(),
            duration: Some("47:13".to_string()),
        };
        let vid_b = MediaRef {
            source_id: "rule34video".to_string(),
            id: "v-2".to_string(),
            kind: MediaKind::Video,
            title: "Video B".to_string(),
            cover_url: None,
            url: "https://example.test/v-2".to_string(),
            duration: Some("10:00".to_string()),
        };
        let mid_a = upsert_media(&db_path, &vid_a, None).expect("upsert vid_a");
        let mid_b = upsert_media(&db_path, &vid_b, None).expect("upsert vid_b");
        upsert_episodes(
            &db_path,
            mid_a,
            &[Episode {
                id: "v-1".to_string(),
                number: 1.0,
                title: Some("Video A".to_string()),
                released_at: None,
            }],
        )
        .expect("ep a");
        upsert_episodes(
            &db_path,
            mid_b,
            &[Episode {
                id: "v-2".to_string(),
                number: 1.0,
                title: Some("Video B".to_string()),
                released_at: None,
            }],
        )
        .expect("ep b");

        let anime = MediaRef {
            source_id: "otakudesu".to_string(),
            id: "an-1".to_string(),
            kind: MediaKind::Anime,
            title: "Anime Test".to_string(),
            cover_url: None,
            url: "https://example.test/an-1".to_string(),
            duration: None,
        };
        let mid_an = upsert_media(&db_path, &anime, None).expect("upsert anime");
        upsert_episodes(
            &db_path,
            mid_an,
            &[
                Episode {
                    id: "ep-1".to_string(),
                    number: 1.0,
                    title: Some("Ep 1".to_string()),
                    released_at: None,
                },
                Episode {
                    id: "ep-2".to_string(),
                    number: 2.0,
                    title: Some("Ep 2".to_string()),
                    released_at: None,
                },
            ],
        )
        .expect("anime eps");

        let db = Database::open(&db_path).expect("open db");
        let eid_a: i64 = db
            .connection()
            .query_row("SELECT id FROM episode WHERE media_id = ?1", [mid_a], |r| {
                r.get(0)
            })
            .expect("eid_a");
        let eid_b: i64 = db
            .connection()
            .query_row("SELECT id FROM episode WHERE media_id = ?1", [mid_b], |r| {
                r.get(0)
            })
            .expect("eid_b");
        let eid_an1: i64 = db
            .connection()
            .query_row(
                "SELECT id FROM episode WHERE media_id = ?1 AND remote_id = 'ep-1'",
                [mid_an],
                |r| r.get(0),
            )
            .expect("eid_an1");
        let eid_an2: i64 = db
            .connection()
            .query_row(
                "SELECT id FROM episode WHERE media_id = ?1 AND remote_id = 'ep-2'",
                [mid_an],
                |r| r.get(0),
            )
            .expect("eid_an2");

        // Video A watched on phone, then Video B on phone, then Video A on PC (synced),
        // then Video A rewatched on phone >30m later.
        for (mid, eid, pos, ts, dev) in [
            (mid_a, eid_a, 10_000, 1_000_000, "phone"),
            (mid_b, eid_b, 20_000, 2_000_000, "phone"),
            (mid_a, eid_a, 30_000, 3_000_000, "desktop"),
            (mid_a, eid_a, 45_000, 9_000_000, "phone"),
            // Anime: ep-1 on phone, ep-2 on phone, ep-1 rewatched on desktop.
            (mid_an, eid_an1, 5_000, 1_000, "phone"),
            (mid_an, eid_an2, 6_000, 2_000, "phone"),
            (mid_an, eid_an1, 12_000, 4_000, "desktop"),
        ] {
            db.connection()
                .execute(
                    "INSERT INTO history (media_id, episode_id, position_ms, watched_at, device_id)
                     VALUES (?1, ?2, ?3, ?4, ?5)",
                    rusqlite::params![mid, eid, pos, ts, dev],
                )
                .expect("insert history");
        }
        let raw_count: i64 = db
            .connection()
            .query_row("SELECT COUNT(*) FROM history", [], |r| r.get(0))
            .expect("raw count");
        assert_eq!(raw_count, 7);
        drop(db);

        // Video history collapses 3 watches of Video A into 1 row moved to the very top.
        let vids = local_history(&db_path, MediaKind::Video, 1).expect("video history");
        assert_eq!(vids.len(), 2);
        assert_eq!(vids[0].media.id, "v-1");
        assert_eq!(vids[0].position_ms, 45_000);
        assert_eq!(vids[0].watched_at, 9_000_000);
        assert_eq!(vids[1].media.id, "v-2");

        // Anime history deduplicates per episode while keeping distinct episodes separate.
        let animes = local_history(&db_path, MediaKind::Anime, 1).expect("anime history");
        assert_eq!(animes.len(), 2);
        assert_eq!(animes[0].episode_remote_id, "ep-1");
        assert_eq!(animes[0].position_ms, 12_000);
        assert_eq!(animes[1].episode_remote_id, "ep-2");
    }

    #[test]
    fn cached_media_bundle_and_library_keys_serve_saved_metadata_offline() {
        let tmp = TempDir::new().expect("temp dir");
        let db_path = tmp.path().join("lumen.db");

        let anime = MediaRef {
            source_id: "otakudesu".to_string(),
            id: "frieren-offline".to_string(),
            kind: MediaKind::Anime,
            title: "Frieren".to_string(),
            cover_url: Some("https://img.test/frieren.jpg".to_string()),
            url: "https://otakudesu.blog/anime/frieren".to_string(),
            duration: Some("24 menit".to_string()),
        };
        let details = MediaDetails {
            reference: anime.clone(),
            synopsis: Some("Kisah penyihir elf offline.".to_string()),
            genres: vec!["Fantasy".to_string(), "Drama".to_string()],
            status: Some("Completed".to_string()),
            year: Some(2023),
            rating: Some(9.2),
            duration: Some("24 menit".to_string()),
            uploader: None,
            schedule_hint: None,
        };
        upsert_media(&db_path, &anime, Some(&details)).expect("upsert");
        cache_episodes_for_media(
            &db_path,
            "otakudesu",
            "frieren-offline",
            &[
                Episode {
                    id: "ep-1".to_string(),
                    number: 1.0,
                    title: Some("Episode 1".to_string()),
                    released_at: None,
                },
                Episode {
                    id: "ep-2".to_string(),
                    number: 2.0,
                    title: Some("Episode 2".to_string()),
                    released_at: None,
                },
            ],
        )
        .expect("cache eps");
        add_to_library(&db_path, &anime, &[]).expect("add lib");

        let keys = list_library_keys(&db_path).expect("keys");
        assert_eq!(keys, vec!["otakudesu:frieren-offline".to_string()]);

        let bundle = get_cached_media_bundle(&db_path, "otakudesu", "frieren-offline")
            .expect("cached bundle");
        assert!(bundle.in_library);
        assert_eq!(bundle.episodes.len(), 2);
        let d = bundle.details.expect("details present");
        assert_eq!(d.synopsis.as_deref(), Some("Kisah penyihir elf offline."));
        assert_eq!(d.genres, vec!["Fantasy", "Drama"]);
        assert_eq!(d.year, Some(2023));
    }

    #[test]
    fn reorders_categories_and_hides_empty_categories_when_filtered_by_source() {
        let tmp = TempDir::new().expect("temp dir");
        let db_path = tmp.path().join("lumen.db");

        let c1 = create_category(&db_path, MediaKind::Video, "Alpha").expect("c1");
        let c2 = create_category(&db_path, MediaKind::Video, "Beta").expect("c2");
        let c3 = create_category(&db_path, MediaKind::Video, "Gamma").expect("c3");

        reorder_categories(&db_path, MediaKind::Video, &[c3.id, c1.id, c2.id]).expect("reorder");
        let ordered = list_categories(&db_path, MediaKind::Video).expect("list");
        let names: Vec<&str> = ordered.iter().map(|c| c.name.as_str()).collect();
        assert_eq!(names, vec!["Gamma", "Alpha", "Beta"]);

        let v_r34 = MediaRef {
            source_id: "rule34video".to_string(),
            id: "v1".to_string(),
            kind: MediaKind::Video,
            title: "Video R34".to_string(),
            cover_url: None,
            url: "https://r34.test/v1".to_string(),
            duration: None,
        };
        let v_tpc = MediaRef {
            source_id: "tubepornclassic".to_string(),
            id: "v2".to_string(),
            kind: MediaKind::Video,
            title: "Video TPC".to_string(),
            cover_url: None,
            url: "https://tpc.test/v2".to_string(),
            duration: None,
        };
        add_to_library(&db_path, &v_r34, &[c1.id]).expect("add r34");
        add_to_library(&db_path, &v_tpc, &[c2.id]).expect("add tpc");

        // Without source filter, all 3 categories stay visible.
        let all_view = query_library(
            &db_path,
            MediaKind::Video,
            &CategoryFilter::All,
            LibrarySort::Name,
            DownloadFilter::All,
            None,
        )
        .expect("all view");
        assert_eq!(all_view.categories.len(), 3);

        // Filtered by rule34video -> only Alpha has matching videos, Beta & Gamma hidden!
        let r34_view = query_library(
            &db_path,
            MediaKind::Video,
            &CategoryFilter::All,
            LibrarySort::Name,
            DownloadFilter::All,
            Some("rule34video"),
        )
        .expect("r34 view");
        let r34_cats: Vec<&str> = r34_view
            .categories
            .iter()
            .map(|c| c.name.as_str())
            .collect();
        assert_eq!(r34_cats, vec!["Alpha"]);
        assert!(!r34_view.has_virtual_favorites);
    }
}
