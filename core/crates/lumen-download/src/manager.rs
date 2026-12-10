use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU8, Ordering};
use std::sync::{Arc, Mutex};

use lumen_db::Database;
use lumen_model::{Episode, MediaKind, MediaRef, StreamKind, VideoSource};
use lumen_net::NetClient;
use rusqlite::OptionalExtension;
use serde::{Deserialize, Serialize};

use crate::auto_delete::{remove_download_artifact, Clock, SystemClock};
use crate::error::DownloadError;
use crate::hls::download_hls;
use crate::mp4::{download_mp4, CTRL_CANCELLED, CTRL_INTERRUPTED, CTRL_PAUSED, CTRL_RUNNING};
use crate::path::episode_output_dir;
use crate::relocate::{relocate_downloads as relocate_downloads_on_disk, RelocateSummary};

pub trait SourceResolver: Send + Sync {
    fn resolve_sources(
        &self,
        media: &MediaRef,
        episode: &Episode,
    ) -> Result<Vec<VideoSource>, String>;
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DownloadItem {
    pub id: i64,
    pub media: MediaRef,
    pub episode_id: String,
    pub episode_number: f32,
    pub episode_title: Option<String>,
    pub location: String,
    pub state: String,
    pub quality: Option<String>,
    pub server: Option<String>,
    pub path: Option<String>,
    pub bytes_done: i64,
    pub bytes_total: Option<i64>,
    pub error: Option<String>,
    pub created_at: i64,
    pub finished_at: Option<i64>,
}

#[derive(Clone)]
pub struct DownloadManager {
    inner: Arc<Inner>,
}

struct Inner {
    db_path: PathBuf,
    download_dir: Mutex<PathBuf>,
    net: NetClient,
    resolver: Arc<dyn SourceResolver>,
    clock: Arc<dyn Clock>,
    max_concurrent_titles: usize,
    max_concurrent_segments: usize,
    active: Mutex<HashMap<i64, Arc<AtomicU8>>>,
}

impl DownloadManager {
    pub fn new(
        db_path: PathBuf,
        download_dir: PathBuf,
        net: NetClient,
        resolver: Arc<dyn SourceResolver>,
    ) -> Self {
        Self::with_config(
            db_path,
            download_dir,
            net,
            resolver,
            Arc::new(SystemClock),
            2,
            4,
        )
    }

    pub fn with_config(
        db_path: PathBuf,
        download_dir: PathBuf,
        net: NetClient,
        resolver: Arc<dyn SourceResolver>,
        clock: Arc<dyn Clock>,
        max_concurrent_titles: usize,
        max_concurrent_segments: usize,
    ) -> Self {
        Self {
            inner: Arc::new(Inner {
                db_path,
                download_dir: Mutex::new(download_dir),
                net,
                resolver,
                clock,
                max_concurrent_titles: max_concurrent_titles.max(1),
                max_concurrent_segments: max_concurrent_segments.max(1),
                active: Mutex::new(HashMap::new()),
            }),
        }
    }

    pub fn set_download_dir(&self, dir: PathBuf) {
        if let Ok(mut guard) = self.inner.download_dir.lock() {
            *guard = dir;
        }
    }

    pub fn download_dir(&self) -> PathBuf {
        self.inner
            .download_dir
            .lock()
            .map(|g| g.clone())
            .unwrap_or_else(|_| PathBuf::from("downloads"))
    }

    pub fn relocate_downloads(&self, new_dir: PathBuf) -> Result<RelocateSummary, DownloadError> {
        let old_dir = self.download_dir();
        let summary = relocate_downloads_on_disk(&self.inner.db_path, &old_dir, &new_dir)?;
        self.set_download_dir(new_dir);
        Ok(summary)
    }

    /// Resets any downloads left in `'downloading'` from an interrupted run back to `'queued'`
    /// while preserving `bytes_done` and partial files on disk, then resumes them.
    pub fn resume_incomplete(&self) -> Result<usize, DownloadError> {
        let db = Database::open(&self.inner.db_path)?;
        let reset = db.connection().execute(
            "UPDATE download SET state = 'queued', error = NULL WHERE state = 'downloading'",
            [],
        )?;
        drop(db);
        self.dispatch_next();
        Ok(reset)
    }

    /// Interrupts active workers cleanly (used during shutdown/tests without changing DB state to failed).
    pub fn shutdown(&self) {
        if let Ok(guard) = self.inner.active.lock() {
            for flag in guard.values() {
                flag.store(CTRL_INTERRUPTED, Ordering::SeqCst);
            }
        }
    }

    /// Enqueues a download for an episode. Enforces the Library gate: media must already exist in `library_entry`.
    pub fn enqueue(
        &self,
        media: &MediaRef,
        episode: &Episode,
        quality: Option<&str>,
        server: Option<&str>,
    ) -> Result<DownloadItem, DownloadError> {
        let db = Database::open(&self.inner.db_path)?;
        let media_id: Option<i64> = db
            .connection()
            .query_row(
                "SELECT m.id FROM media m
                 INNER JOIN library_entry le ON le.media_id = m.id
                 WHERE m.source_id = ?1 AND m.remote_id = ?2",
                rusqlite::params![media.source_id, media.id],
                |r| r.get(0),
            )
            .optional()?;

        let Some(media_id) = media_id else {
            return Err(DownloadError::LibraryRequired);
        };

        db.connection().execute(
            "INSERT INTO episode (media_id, remote_id, number, title, released_at)
             VALUES (?1, ?2, ?3, ?4, ?5)
             ON CONFLICT(media_id, remote_id) DO UPDATE SET
               number = excluded.number,
               title = COALESCE(excluded.title, episode.title),
               released_at = COALESCE(excluded.released_at, episode.released_at)",
            rusqlite::params![
                media_id,
                episode.id,
                f64::from(episode.number),
                episode.title,
                episode.released_at,
            ],
        )?;

        let episode_db_id: i64 = db.connection().query_row(
            "SELECT id FROM episode WHERE media_id = ?1 AND remote_id = ?2",
            rusqlite::params![media_id, episode.id],
            |r| r.get(0),
        )?;

        // Check existing row for this episode.
        let existing: Option<(i64, String, Option<String>)> = db
            .connection()
            .query_row(
                "SELECT id, state, path FROM download
                 WHERE episode_id = ?1 ORDER BY id DESC LIMIT 1",
                [episode_db_id],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .optional()?;

        let download_id = if let Some((id, state, path)) = existing {
            match state.as_str() {
                "done" if path.as_deref().is_some_and(|p| Path::new(p).exists()) => id,
                "queued" | "downloading" => id,
                _ => {
                    db.connection().execute(
                        "UPDATE download
                         SET state = 'queued',
                             quality = COALESCE(?2, quality),
                             server = COALESCE(?3, server),
                             error = NULL
                         WHERE id = ?1",
                        rusqlite::params![id, quality, server],
                    )?;
                    id
                }
            }
        } else {
            let now = self.inner.clock.now_ms();
            let location = if cfg!(target_os = "android") {
                "hp"
            } else {
                "pc"
            };
            db.connection().execute(
                "INSERT INTO download (episode_id, location, state, quality, server, created_at)
                 VALUES (?1, ?2, 'queued', ?3, ?4, ?5)",
                rusqlite::params![episode_db_id, location, quality, server, now],
            )?;
            db.connection().last_insert_rowid()
        };

        let item = query_single_download(db.connection(), download_id)?;
        drop(db);
        self.dispatch_next();
        Ok(item)
    }

    pub fn list_downloads(
        &self,
        kind: Option<MediaKind>,
    ) -> Result<Vec<DownloadItem>, DownloadError> {
        let db = Database::open(&self.inner.db_path)?;
        let (sql, param): (&str, Option<&str>) = match kind {
            Some(k) => (
                "SELECT d.id, m.source_id, m.remote_id, m.kind, m.title, m.cover_url, m.url,
                        e.remote_id, e.number, e.title,
                        d.location, d.state, d.quality, d.server, d.path,
                        d.bytes_done, d.bytes_total, d.error, d.created_at, d.finished_at
                 FROM download d
                 INNER JOIN episode e ON e.id = d.episode_id
                 INNER JOIN media m ON m.id = e.media_id
                 WHERE m.kind = ?1
                 ORDER BY CASE d.state
                   WHEN 'downloading' THEN 0
                   WHEN 'queued' THEN 1
                   WHEN 'paused' THEN 2
                   WHEN 'waiting_pc' THEN 3
                   WHEN 'failed' THEN 4
                   ELSE 5 END, d.created_at DESC",
                Some(k.as_str()),
            ),
            None => (
                "SELECT d.id, m.source_id, m.remote_id, m.kind, m.title, m.cover_url, m.url,
                        e.remote_id, e.number, e.title,
                        d.location, d.state, d.quality, d.server, d.path,
                        d.bytes_done, d.bytes_total, d.error, d.created_at, d.finished_at
                 FROM download d
                 INNER JOIN episode e ON e.id = d.episode_id
                 INNER JOIN media m ON m.id = e.media_id
                 ORDER BY d.created_at DESC",
                None,
            ),
        };
        let mut stmt = db.connection().prepare(sql)?;
        let rows = if let Some(k) = param {
            stmt.query_map([k], map_download_row)?
                .collect::<Result<Vec<_>, _>>()?
        } else {
            stmt.query_map([], map_download_row)?
                .collect::<Result<Vec<_>, _>>()?
        };
        Ok(rows)
    }

    pub fn pause(&self, download_id: i64) -> Result<(), DownloadError> {
        if let Ok(guard) = self.inner.active.lock() {
            if let Some(flag) = guard.get(&download_id) {
                flag.store(CTRL_PAUSED, Ordering::SeqCst);
            }
        }
        let db = Database::open(&self.inner.db_path)?;
        db.connection().execute(
            "UPDATE download SET state = 'paused'
             WHERE id = ?1 AND state IN ('queued', 'downloading')",
            [download_id],
        )?;
        Ok(())
    }

    pub fn resume(&self, download_id: i64) -> Result<(), DownloadError> {
        let db = Database::open(&self.inner.db_path)?;
        db.connection().execute(
            "UPDATE download SET state = 'queued', error = NULL
             WHERE id = ?1 AND state IN ('paused', 'failed')",
            [download_id],
        )?;
        drop(db);
        self.dispatch_next();
        Ok(())
    }

    pub fn cancel(&self, download_id: i64) -> Result<(), DownloadError> {
        if let Ok(guard) = self.inner.active.lock() {
            if let Some(flag) = guard.get(&download_id) {
                flag.store(CTRL_CANCELLED, Ordering::SeqCst);
            }
        }
        let db = Database::open(&self.inner.db_path)?;
        let existing_path: Option<String> = db
            .connection()
            .query_row(
                "SELECT path FROM download WHERE id = ?1",
                [download_id],
                |r| r.get(0),
            )
            .optional()?
            .flatten();
        if let Some(p) = existing_path {
            remove_download_artifact(Path::new(&p));
        }
        db.connection()
            .execute("DELETE FROM download WHERE id = ?1", [download_id])?;
        drop(db);
        self.dispatch_next();
        Ok(())
    }

    pub fn downloaded_episode_ids(
        &self,
        source_id: &str,
        remote_id: &str,
    ) -> Result<Vec<String>, DownloadError> {
        let db = Database::open(&self.inner.db_path)?;
        let mut stmt = db.connection().prepare(
            "SELECT e.remote_id, d.path
             FROM download d
             INNER JOIN episode e ON e.id = d.episode_id
             INNER JOIN media m ON m.id = e.media_id
             WHERE m.source_id = ?1 AND m.remote_id = ?2
               AND d.state = 'done' AND d.path IS NOT NULL",
        )?;
        let rows = stmt
            .query_map(rusqlite::params![source_id, remote_id], |r| {
                Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
            })?
            .collect::<Result<Vec<_>, _>>()?;
        Ok(rows
            .into_iter()
            .filter(|(_, p)| Path::new(p).exists())
            .map(|(ep_id, _)| ep_id)
            .collect())
    }

    pub fn has_downloaded_files(
        &self,
        source_id: &str,
        remote_id: &str,
    ) -> Result<bool, DownloadError> {
        Ok(!self
            .downloaded_episode_ids(source_id, remote_id)?
            .is_empty())
    }

    /// Queues an episode for PC download while PC Hub is unreachable (`state = 'waiting_pc'`).
    /// Still enforces the Library gate.
    pub fn enqueue_waiting_pc(
        &self,
        media: &MediaRef,
        episode: &Episode,
        quality: Option<&str>,
        server: Option<&str>,
    ) -> Result<DownloadItem, DownloadError> {
        let db = Database::open(&self.inner.db_path)?;
        let media_id: Option<i64> = db
            .connection()
            .query_row(
                "SELECT m.id FROM media m
                 INNER JOIN library_entry le ON le.media_id = m.id
                 WHERE m.source_id = ?1 AND m.remote_id = ?2",
                rusqlite::params![media.source_id, media.id],
                |r| r.get(0),
            )
            .optional()?;
        let Some(media_id) = media_id else {
            return Err(DownloadError::LibraryRequired);
        };

        db.connection().execute(
            "INSERT INTO episode (media_id, remote_id, number, title, released_at)
             VALUES (?1, ?2, ?3, ?4, ?5)
             ON CONFLICT(media_id, remote_id) DO UPDATE SET
               number = excluded.number,
               title = COALESCE(excluded.title, episode.title)",
            rusqlite::params![
                media_id,
                episode.id,
                f64::from(episode.number),
                episode.title,
                episode.released_at,
            ],
        )?;
        let episode_db_id: i64 = db.connection().query_row(
            "SELECT id FROM episode WHERE media_id = ?1 AND remote_id = ?2",
            rusqlite::params![media_id, episode.id],
            |r| r.get(0),
        )?;

        let existing: Option<i64> = db
            .connection()
            .query_row(
                "SELECT id FROM download WHERE episode_id = ?1 AND state = 'waiting_pc' LIMIT 1",
                [episode_db_id],
                |r| r.get(0),
            )
            .optional()?;

        let id = if let Some(existing_id) = existing {
            existing_id
        } else {
            let now = self.inner.clock.now_ms();
            db.connection().execute(
                "INSERT INTO download (episode_id, location, state, quality, server, created_at)
                 VALUES (?1, 'pc', 'waiting_pc', ?2, ?3, ?4)",
                rusqlite::params![episode_db_id, quality, server, now],
            )?;
            db.connection().last_insert_rowid()
        };
        query_single_download(db.connection(), id)
    }

    pub fn list_waiting_pc(&self) -> Result<Vec<DownloadItem>, DownloadError> {
        let all = self.list_downloads(None)?;
        Ok(all
            .into_iter()
            .filter(|d| d.state == "waiting_pc")
            .collect())
    }

    pub fn remove_download_record(&self, download_id: i64) -> Result<(), DownloadError> {
        let db = Database::open(&self.inner.db_path)?;
        db.connection()
            .execute("DELETE FROM download WHERE id = ?1", [download_id])?;
        Ok(())
    }

    fn dispatch_next(&self) {
        let Ok(mut active) = self.inner.active.lock() else {
            return;
        };
        while active.len() < self.inner.max_concurrent_titles {
            let Ok(db) = Database::open(&self.inner.db_path) else {
                return;
            };
            let next_id: Option<i64> = db
                .connection()
                .query_row(
                    "SELECT id FROM download WHERE state = 'queued' ORDER BY created_at ASC, id ASC LIMIT 1",
                    [],
                    |r| r.get(0),
                )
                .optional()
                .ok()
                .flatten();

            let Some(id) = next_id else {
                return;
            };
            if active.contains_key(&id) {
                return;
            }
            if db
                .connection()
                .execute(
                    "UPDATE download SET state = 'downloading', error = NULL WHERE id = ?1 AND state = 'queued'",
                    [id],
                )
                .unwrap_or(0)
                == 0
            {
                return;
            }

            let flag = Arc::new(AtomicU8::new(CTRL_RUNNING));
            active.insert(id, Arc::clone(&flag));
            let mgr = self.clone();
            std::thread::spawn(move || {
                mgr.run_job(id, flag);
            });
        }
    }

    fn run_job(&self, download_id: i64, ctrl: Arc<AtomicU8>) {
        let result = self.execute_job(download_id, &ctrl);

        if let Ok(db) = Database::open(&self.inner.db_path) {
            match result {
                Ok((final_path, quality, server)) => {
                    let now = self.inner.clock.now_ms();
                    let _ = db.connection().execute(
                        "UPDATE download
                         SET state = 'done',
                             path = ?2,
                             quality = COALESCE(?3, quality),
                             server = COALESCE(?4, server),
                             error = NULL,
                             finished_at = ?5
                         WHERE id = ?1",
                        rusqlite::params![
                            download_id,
                            final_path.to_string_lossy().to_string(),
                            quality,
                            server,
                            now
                        ],
                    );
                }
                Err(DownloadError::Paused) => {
                    let _ = db.connection().execute(
                        "UPDATE download SET state = 'paused' WHERE id = ?1",
                        [download_id],
                    );
                }
                Err(DownloadError::Cancelled) => {
                    if let Ok(Some(Some(p))) = db
                        .connection()
                        .query_row(
                            "SELECT path FROM download WHERE id = ?1",
                            [download_id],
                            |r| r.get::<_, Option<String>>(0),
                        )
                        .optional()
                    {
                        remove_download_artifact(Path::new(&p));
                    }
                    let _ = db
                        .connection()
                        .execute("DELETE FROM download WHERE id = ?1", [download_id]);
                }
                Err(DownloadError::Interrupted) => {
                    // Leave state='downloading' and bytes_done intact for startup resume.
                }
                Err(err) => {
                    let _ = db.connection().execute(
                        "UPDATE download SET state = 'failed', error = ?2 WHERE id = ?1",
                        rusqlite::params![download_id, err.to_string()],
                    );
                }
            }
        }

        if let Ok(mut active) = self.inner.active.lock() {
            active.remove(&download_id);
        }
        if ctrl.load(Ordering::SeqCst) != CTRL_INTERRUPTED {
            self.dispatch_next();
        }
    }

    fn execute_job(
        &self,
        download_id: i64,
        ctrl: &AtomicU8,
    ) -> Result<(PathBuf, Option<String>, Option<String>), DownloadError> {
        let item = {
            let db = Database::open(&self.inner.db_path)?;
            query_single_download(db.connection(), download_id)?
        };
        let ep = Episode {
            id: item.episode_id.clone(),
            number: item.episode_number,
            title: item.episode_title.clone(),
            released_at: None,
        };
        let sources = self
            .inner
            .resolver
            .resolve_sources(&item.media, &ep)
            .map_err(DownloadError::Message)?;
        let selected = pick_source(&sources, item.quality.as_deref(), item.server.as_deref())
            .ok_or(DownloadError::NoSource)?;

        let out_dir = episode_output_dir(&self.download_dir(), &item.media, &ep);
        let hint_path = match selected.kind {
            StreamKind::Hls => out_dir.join("index.m3u8"),
            _ => out_dir.join("video.mp4"),
        };

        // Store target path early so cancel() can clean up partial files cleanly.
        {
            let db = Database::open(&self.inner.db_path)?;
            let _ = db.connection().execute(
                "UPDATE download SET path = ?2, quality = COALESCE(?3, quality), server = COALESCE(?4, server)
                 WHERE id = ?1",
                rusqlite::params![
                    download_id,
                    hint_path.to_string_lossy().to_string(),
                    selected.quality,
                    selected.server
                ],
            );
        }

        let client = self.inner.net.streaming_client()?;
        let db_path = self.inner.db_path.clone();
        let update_progress = move |done: i64, total: Option<i64>| {
            if let Ok(db) = Database::open(&db_path) {
                let _ = db.connection().execute(
                    "UPDATE download SET bytes_done = ?2, bytes_total = COALESCE(?3, bytes_total) WHERE id = ?1",
                    rusqlite::params![download_id, done, total],
                );
            }
        };

        let final_path = match selected.kind {
            StreamKind::Hls => download_hls(
                &client,
                selected,
                item.quality.as_deref(),
                &out_dir,
                self.inner.max_concurrent_segments,
                ctrl,
                update_progress,
            )?,
            _ => download_mp4(&client, selected, &out_dir, ctrl, update_progress)?,
        };

        Ok((
            final_path,
            selected.quality.clone(),
            Some(selected.server.clone()),
        ))
    }
}

fn pick_source<'a>(
    sources: &'a [VideoSource],
    preferred_quality: Option<&str>,
    preferred_server: Option<&str>,
) -> Option<&'a VideoSource> {
    if sources.is_empty() {
        return None;
    }
    if let (Some(q), Some(s)) = (preferred_quality, preferred_server) {
        if let Some(found) = sources
            .iter()
            .find(|v| v.server.eq_ignore_ascii_case(s) && v.quality.as_deref() == Some(q))
        {
            return Some(found);
        }
    }
    if let Some(q) = preferred_quality {
        if let Some(found) = sources.iter().find(|v| v.quality.as_deref() == Some(q)) {
            return Some(found);
        }
    }
    if let Some(s) = preferred_server {
        if let Some(found) = sources.iter().find(|v| v.server.eq_ignore_ascii_case(s)) {
            return Some(found);
        }
    }
    // Prefer MP4 over HLS if no preference is set for faster direct resume, otherwise first source.
    sources
        .iter()
        .find(|v| matches!(v.kind, StreamKind::Mp4))
        .or_else(|| sources.first())
}

fn query_single_download(
    conn: &rusqlite::Connection,
    download_id: i64,
) -> Result<DownloadItem, DownloadError> {
    conn.query_row(
        "SELECT d.id, m.source_id, m.remote_id, m.kind, m.title, m.cover_url, m.url,
                e.remote_id, e.number, e.title,
                d.location, d.state, d.quality, d.server, d.path,
                d.bytes_done, d.bytes_total, d.error, d.created_at, d.finished_at
         FROM download d
         INNER JOIN episode e ON e.id = d.episode_id
         INNER JOIN media m ON m.id = e.media_id
         WHERE d.id = ?1",
        [download_id],
        map_download_row,
    )
    .map_err(DownloadError::Sqlite)
}

fn map_download_row(row: &rusqlite::Row<'_>) -> rusqlite::Result<DownloadItem> {
    let kind_str: String = row.get(3)?;
    let kind = match kind_str.as_str() {
        "film" => MediaKind::Film,
        "video" => MediaKind::Video,
        _ => MediaKind::Anime,
    };
    Ok(DownloadItem {
        id: row.get(0)?,
        media: MediaRef {
            source_id: row.get(1)?,
            id: row.get(2)?,
            kind,
            title: row.get(4)?,
            cover_url: row.get(5)?,
            url: row.get(6)?,
            duration: None,
        },
        episode_id: row.get(7)?,
        episode_number: row.get::<_, f64>(8)? as f32,
        episode_title: row.get(9)?,
        location: row.get(10)?,
        state: row.get(11)?,
        quality: row.get(12)?,
        server: row.get(13)?,
        path: row.get(14)?,
        bytes_done: row.get(15)?,
        bytes_total: row.get(16)?,
        error: row.get(17)?,
        created_at: row.get(18)?,
        finished_at: row.get(19)?,
    })
}
