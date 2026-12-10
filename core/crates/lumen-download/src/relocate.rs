use std::fs;
use std::path::{Component, Path, PathBuf};

use lumen_db::Database;
use lumen_model::{Episode, MediaKind, MediaRef};
use serde::{Deserialize, Serialize};

use crate::error::DownloadError;
use crate::path::episode_output_dir;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RelocateSummary {
    pub moved_count: u32,
    pub failed_count: u32,
    pub skipped_active: u32,
    pub new_dir: String,
}

struct RelocateRow {
    download_id: i64,
    path: String,
    media: MediaRef,
    episode: Episode,
}

/// Moves existing downloaded episode artifacts from `old_dir` to `new_dir`
/// and updates `download.path` in SQLite for every moved entry.
///
/// Actively downloading rows (`state = 'downloading'`) are left untouched and
/// counted in `skipped_active` so in-flight writers are never corrupted.
pub fn relocate_downloads(
    db_path: &Path,
    old_dir: &Path,
    new_dir: &Path,
) -> Result<RelocateSummary, DownloadError> {
    fs::create_dir_all(new_dir)?;
    let new_dir_str = new_dir.to_string_lossy().to_string();

    if paths_equal(old_dir, new_dir) {
        return Ok(RelocateSummary {
            moved_count: 0,
            failed_count: 0,
            skipped_active: 0,
            new_dir: new_dir_str,
        });
    }

    let db = Database::open(db_path)?;
    let skipped_active: u32 = db
        .connection()
        .query_row(
            "SELECT COUNT(*) FROM download WHERE state = 'downloading'",
            [],
            |r| r.get::<_, i64>(0),
        )
        .unwrap_or(0)
        .max(0) as u32;

    let rows = load_relocatable_rows(&db)?;
    let mut moved_count = 0u32;
    let mut failed_count = 0u32;

    for row in rows {
        match relocate_single(&db, &row, old_dir, new_dir) {
            Ok(true) => moved_count += 1,
            Ok(false) => {}
            Err(_) => failed_count += 1,
        }
    }

    Ok(RelocateSummary {
        moved_count,
        failed_count,
        skipped_active,
        new_dir: new_dir_str,
    })
}

fn load_relocatable_rows(db: &Database) -> Result<Vec<RelocateRow>, DownloadError> {
    let mut stmt = db.connection().prepare(
        "SELECT d.id, d.path,
                m.source_id, m.remote_id, m.kind, m.title, m.cover_url, m.url,
                e.remote_id, e.number, e.title
         FROM download d
         INNER JOIN episode e ON e.id = d.episode_id
         INNER JOIN media m ON m.id = e.media_id
         WHERE d.path IS NOT NULL
           AND TRIM(d.path) != ''
           AND d.state != 'downloading'
         ORDER BY d.id ASC",
    )?;
    let iter = stmt.query_map([], |r| {
        let kind_str: String = r.get(4)?;
        let kind = match kind_str.as_str() {
            "film" => MediaKind::Film,
            "video" => MediaKind::Video,
            _ => MediaKind::Anime,
        };
        Ok(RelocateRow {
            download_id: r.get(0)?,
            path: r.get(1)?,
            media: MediaRef {
                source_id: r.get(2)?,
                id: r.get(3)?,
                kind,
                title: r.get(5)?,
                cover_url: r.get(6)?,
                url: r.get(7)?,
                duration: None,
            },
            episode: Episode {
                id: r.get(8)?,
                number: r.get::<_, f64>(9)? as f32,
                title: r.get(10)?,
                released_at: None,
            },
        })
    })?;

    let mut out = Vec::new();
    for item in iter {
        out.push(item?);
    }
    Ok(out)
}

fn relocate_single(
    db: &Database,
    row: &RelocateRow,
    old_dir: &Path,
    new_dir: &Path,
) -> Result<bool, DownloadError> {
    let old_path = PathBuf::from(&row.path);
    let file_name = old_path
        .file_name()
        .and_then(|n| n.to_str())
        .map(str::to_string);

    let is_episode_bundle = matches!(
        file_name.as_deref(),
        Some("video.mp4" | "index.m3u8" | "video.mp4.part")
    );

    if old_path.is_dir() || is_episode_bundle {
        let src_dir = if old_path.is_dir() {
            old_path.clone()
        } else {
            let Some(parent) = old_path.parent() else {
                return Ok(false);
            };
            parent.to_path_buf()
        };

        if !src_dir.exists() {
            return Ok(false);
        }

        let dst_dir = compute_target_dir(&src_dir, old_dir, new_dir, &row.media, &row.episode);
        if paths_equal(&src_dir, &dst_dir) {
            return Ok(false);
        }
        if is_subpath(&dst_dir, &src_dir) {
            return Err(DownloadError::Message(
                "Folder tujuan tidak boleh berada di dalam folder unduhan asal".to_string(),
            ));
        }

        move_dir_with_fallback(&src_dir, &dst_dir)?;

        let new_file_path = if old_path.is_dir() {
            dst_dir
        } else if let Some(name) = file_name {
            dst_dir.join(name)
        } else {
            dst_dir
        };

        db.connection().execute(
            "UPDATE download SET path = ?2 WHERE id = ?1",
            rusqlite::params![row.download_id, new_file_path.to_string_lossy().to_string()],
        )?;
        cleanup_empty_ancestors(src_dir.parent(), old_dir);
        return Ok(true);
    }

    if !old_path.exists() {
        return Ok(false);
    }

    let Some(name) = file_name else {
        return Ok(false);
    };
    let dst_dir = if let Some(parent) = old_path.parent() {
        compute_target_dir(parent, old_dir, new_dir, &row.media, &row.episode)
    } else {
        episode_output_dir(new_dir, &row.media, &row.episode)
    };
    let dst_file = dst_dir.join(name);
    if paths_equal(&old_path, &dst_file) {
        return Ok(false);
    }

    move_file_with_fallback(&old_path, &dst_file)?;
    db.connection().execute(
        "UPDATE download SET path = ?2 WHERE id = ?1",
        rusqlite::params![row.download_id, dst_file.to_string_lossy().to_string()],
    )?;
    cleanup_empty_ancestors(old_path.parent(), old_dir);
    Ok(true)
}

fn compute_target_dir(
    src_dir: &Path,
    old_dir: &Path,
    new_dir: &Path,
    media: &MediaRef,
    episode: &Episode,
) -> PathBuf {
    if let Some(rel) = strip_prefix_normalized(src_dir, old_dir) {
        if !rel.as_os_str().is_empty() {
            return new_dir.join(rel);
        }
    }
    episode_output_dir(new_dir, media, episode)
}

fn move_dir_with_fallback(src_dir: &Path, dst_dir: &Path) -> Result<(), DownloadError> {
    if let Some(parent) = dst_dir.parent() {
        fs::create_dir_all(parent)?;
    }
    if !dst_dir.exists() && fs::rename(src_dir, dst_dir).is_ok() {
        return Ok(());
    }
    copy_dir_recursive(src_dir, dst_dir)?;
    fs::remove_dir_all(src_dir)?;
    Ok(())
}

fn copy_dir_recursive(src: &Path, dst: &Path) -> Result<(), DownloadError> {
    fs::create_dir_all(dst)?;
    for entry in fs::read_dir(src)? {
        let entry = entry?;
        let src_path = entry.path();
        let dst_path = dst.join(entry.file_name());
        let file_type = entry.file_type()?;
        if file_type.is_dir() {
            copy_dir_recursive(&src_path, &dst_path)?;
        } else if file_type.is_file() {
            let expected_len = entry.metadata()?.len();
            let copied = fs::copy(&src_path, &dst_path)?;
            if copied != expected_len {
                return Err(DownloadError::Message(format!(
                    "Salinan file tidak lengkap: {}",
                    dst_path.display()
                )));
            }
        }
    }
    Ok(())
}

fn move_file_with_fallback(src: &Path, dst: &Path) -> Result<(), DownloadError> {
    if let Some(parent) = dst.parent() {
        fs::create_dir_all(parent)?;
    }
    if fs::rename(src, dst).is_ok() {
        return Ok(());
    }
    let expected_len = fs::metadata(src)?.len();
    let copied = fs::copy(src, dst)?;
    if copied != expected_len {
        return Err(DownloadError::Message(format!(
            "Salinan file tidak lengkap: {}",
            dst.display()
        )));
    }
    fs::remove_file(src)?;
    Ok(())
}

fn cleanup_empty_ancestors(start: Option<&Path>, stop_at: &Path) {
    let mut current = start.map(Path::to_path_buf);
    while let Some(dir) = current {
        if paths_equal(&dir, stop_at) || !is_subpath(&dir, stop_at) {
            break;
        }
        if fs::remove_dir(&dir).is_err() {
            break;
        }
        current = dir.parent().map(Path::to_path_buf);
    }
}

fn clean_raw_components(path: &Path) -> Vec<std::ffi::OsString> {
    let resolved = fs::canonicalize(path).unwrap_or_else(|_| path.to_path_buf());
    let mut parts = Vec::new();
    for comp in resolved.components() {
        match comp {
            Component::CurDir => {}
            Component::ParentDir => {
                parts.pop();
            }
            other => {
                parts.push(other.as_os_str().to_os_string());
            }
        }
    }
    parts
}

fn normalized_components(path: &Path) -> Vec<String> {
    clean_raw_components(path)
        .into_iter()
        .map(|raw| {
            let mut s = raw.to_string_lossy().to_string();
            if cfg!(windows) {
                if let Some(stripped) = s.strip_prefix(r"\\?\") {
                    s = stripped.to_string();
                }
                s = s.to_ascii_lowercase();
            }
            s
        })
        .collect()
}

fn paths_equal(a: &Path, b: &Path) -> bool {
    normalized_components(a) == normalized_components(b)
}

fn is_subpath(child: &Path, parent: &Path) -> bool {
    let c = normalized_components(child);
    let p = normalized_components(parent);
    c.len() > p.len() && c[..p.len()] == p[..]
}

fn strip_prefix_normalized(path: &Path, base: &Path) -> Option<PathBuf> {
    let p_norm = normalized_components(path);
    let b_norm = normalized_components(base);
    if p_norm.len() < b_norm.len() || p_norm[..b_norm.len()] != b_norm[..] {
        return None;
    }
    let raw_comps = clean_raw_components(path);
    if raw_comps.len() < b_norm.len() {
        return None;
    }
    let mut rel = PathBuf::new();
    for comp in &raw_comps[b_norm.len()..] {
        rel.push(comp);
    }
    Some(rel)
}
