pub mod migrations;

use std::path::Path;

use rusqlite::Connection;
use thiserror::Error;

#[derive(Debug, Error)]
pub enum DbError {
    #[error("kesalahan SQLite: {0}")]
    Sqlite(#[from] rusqlite::Error),
    #[error("kesalahan IO: {0}")]
    Io(#[from] std::io::Error),
}

pub struct Database {
    conn: Connection,
}

impl Database {
    pub fn open(path: impl AsRef<Path>) -> Result<Self, DbError> {
        let path = path.as_ref();
        if let Some(parent) = path.parent() {
            if !parent.as_os_str().is_empty() {
                std::fs::create_dir_all(parent)?;
            }
        }
        let mut conn = Connection::open(path)?;
        configure_pragmas(&conn)?;
        migrations::run_migrations(&mut conn)?;
        Ok(Self { conn })
    }

    pub fn open_in_memory() -> Result<Self, DbError> {
        let mut conn = Connection::open_in_memory()?;
        configure_pragmas(&conn)?;
        migrations::run_migrations(&mut conn)?;
        Ok(Self { conn })
    }

    pub fn connection(&self) -> &Connection {
        &self.conn
    }

    pub fn schema_version(&self) -> Result<i64, DbError> {
        let version = self.conn.query_row(
            "SELECT COALESCE(MAX(version), 0) FROM schema_migrations",
            [],
            |row| row.get(0),
        )?;
        Ok(version)
    }
}

fn configure_pragmas(conn: &Connection) -> Result<(), DbError> {
    conn.execute_batch(
        "PRAGMA foreign_keys = ON;
         PRAGMA journal_mode = WAL;
         PRAGMA busy_timeout = 5000;",
    )?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::NamedTempFile;

    const EXPECTED_TABLES: &[&str] = &[
        "category",
        "change_log",
        "download",
        "episode",
        "extension",
        "history",
        "library_category",
        "library_entry",
        "media",
        "peer",
        "progress",
        "release_observation",
        "repo",
        "schedule_state",
        "schema_migrations",
        "setting",
        "skip_mark",
    ];

    #[test]
    fn migrates_temp_file_database_and_is_idempotent() {
        let temp_file = NamedTempFile::new().expect("temp file");
        let db_path = temp_file.path().to_path_buf();

        let db = Database::open(&db_path).expect("open and migrate");
        assert_eq!(
            db.schema_version().expect("version"),
            migrations::latest_version()
        );

        let mut stmt = db
            .connection()
            .prepare(
                "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
            )
            .expect("prepare");
        let tables: Vec<String> = stmt
            .query_map([], |row| row.get(0))
            .expect("query")
            .collect::<Result<_, _>>()
            .expect("collect");

        assert_eq!(tables, EXPECTED_TABLES);
        drop(stmt);
        drop(db);

        // Re-opening the same file must succeed without re-running applied migrations.
        let reopened = Database::open(&db_path).expect("reopen");
        assert_eq!(
            reopened.schema_version().expect("version after reopen"),
            migrations::latest_version()
        );
    }

    #[test]
    fn enforces_foreign_keys_and_check_constraints() {
        let db = Database::open_in_memory().expect("in-memory db");

        // Foreign key violation: library_entry referencing non-existent media_id.
        let fk_err = db.connection().execute(
            "INSERT INTO library_entry (media_id, added_at) VALUES (999, 1000)",
            [],
        );
        assert!(fk_err.is_err());

        // Seed valid media + episode.
        db.connection()
            .execute(
                "INSERT INTO media (source_id, remote_id, kind, title, url, updated_at)
                 VALUES ('otakudesu', 'm1', 'anime', 'Judul Uji', 'https://example.test/m1', 1000)",
                [],
            )
            .expect("insert media");
        let media_id = db.connection().last_insert_rowid();
        db.connection()
            .execute(
                "INSERT INTO episode (media_id, remote_id, number) VALUES (?1, 'ep1', 1.0)",
                [media_id],
            )
            .expect("insert episode");
        let episode_id = db.connection().last_insert_rowid();

        // Invalid download location should be rejected by CHECK constraint.
        let check_err = db.connection().execute(
            "INSERT INTO download (episode_id, location, state, created_at)
             VALUES (?1, 'cloud', 'queued', 1000)",
            [episode_id],
        );
        assert!(check_err.is_err());
    }
}
