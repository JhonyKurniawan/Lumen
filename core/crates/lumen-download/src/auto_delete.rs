use std::path::Path;
use std::sync::atomic::{AtomicI64, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};

use lumen_db::Database;

use crate::error::DownloadError;

const DAY_MS: i64 = 86_400_000;

pub trait Clock: Send + Sync {
    fn now_ms(&self) -> i64;
}

#[derive(Debug, Default, Clone, Copy)]
pub struct SystemClock;

impl Clock for SystemClock {
    fn now_ms(&self) -> i64 {
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_millis() as i64)
            .unwrap_or(0)
    }
}

#[derive(Debug)]
pub struct FakeClock {
    now: AtomicI64,
}

impl FakeClock {
    pub fn new(initial_ms: i64) -> Self {
        Self {
            now: AtomicI64::new(initial_ms),
        }
    }

    pub fn advance_days(&self, days: i64) {
        self.now.fetch_add(days * DAY_MS, Ordering::SeqCst);
    }

    pub fn set_ms(&self, ms: i64) {
        self.now.store(ms, Ordering::SeqCst);
    }
}

impl Clock for FakeClock {
    fn now_ms(&self) -> i64 {
        self.now.load(Ordering::SeqCst)
    }
}

/// Removes downloaded files for episodes marked `completed = 1` whose `progress.updated_at`
/// is at least `retention_days` older than `clock.now_ms()`.
pub fn run_auto_delete(
    db_path: &Path,
    retention_days: u32,
    clock: &dyn Clock,
) -> Result<u32, DownloadError> {
    let cutoff_ms = clock.now_ms() - (i64::from(retention_days) * DAY_MS);
    let db = Database::open(db_path)?;

    let targets: Vec<(i64, Option<String>)> = {
        let mut stmt = db.connection().prepare(
            "SELECT d.id, d.path
             FROM download d
             INNER JOIN progress p ON p.episode_id = d.episode_id
             WHERE d.state = 'done'
               AND p.completed = 1
               AND p.updated_at <= ?1",
        )?;
        let rows = stmt
            .query_map([cutoff_ms], |row| Ok((row.get(0)?, row.get(1)?)))?
            .collect::<Result<Vec<_>, _>>()?;
        rows
    };

    let mut deleted = 0u32;
    for (download_id, path_opt) in targets {
        if let Some(p) = path_opt {
            remove_download_artifact(Path::new(&p));
        }
        db.connection()
            .execute("DELETE FROM download WHERE id = ?1", [download_id])?;
        deleted += 1;
    }

    Ok(deleted)
}

pub fn remove_download_artifact(path: &Path) {
    if path.is_dir() {
        let _ = std::fs::remove_dir_all(path);
        return;
    }
    if let Some(parent) = path.parent() {
        let file_name = path
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or_default();
        if file_name == "index.m3u8" || file_name == "video.mp4" || file_name == "video.mp4.part" {
            let _ = std::fs::remove_dir_all(parent);
            return;
        }
    }
    if path.exists() {
        let _ = std::fs::remove_file(path);
    }
}
