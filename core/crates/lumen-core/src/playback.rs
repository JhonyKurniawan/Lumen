use std::path::Path;

use lumen_db::Database;
use lumen_model::{Episode, IdInput, MediaRef, StreamKind, Subtitle, VideoSource};
use rusqlite::OptionalExtension;
use serde::{Deserialize, Serialize};

use crate::extensions::{CoreError, ExtensionManager};
use crate::library::{self, now_ms};
use crate::subtitle;

const HISTORY_COALESCE_WINDOW_MS: i64 = 30 * 60 * 1000;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SkipMark {
    pub intro_start_ms: Option<i64>,
    pub intro_end_ms: Option<i64>,
    pub outro_start_ms: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PlaybackResolution {
    pub origin: String,
    pub sources: Vec<VideoSource>,
    pub resume_position_ms: i64,
    pub duration_ms: i64,
    pub skip_mark: Option<SkipMark>,
    pub http_proxy: Option<String>,
}

pub fn resolve_playback(
    db_path: &Path,
    extensions: &ExtensionManager,
    media: &MediaRef,
    episode: &Episode,
) -> Result<PlaybackResolution, CoreError> {
    resolve_playback_with_hub(db_path, extensions, media, episode, || None)
}

pub fn resolve_playback_with_hub<F>(
    db_path: &Path,
    extensions: &ExtensionManager,
    media: &MediaRef,
    episode: &Episode,
    hub_lookup: F,
) -> Result<PlaybackResolution, CoreError>
where
    F: FnOnce() -> Option<VideoSource>,
{
    let media_id = library::upsert_media(db_path, media, None)?;
    library::upsert_episodes(db_path, media_id, std::slice::from_ref(episode))?;

    let db = Database::open(db_path)?;
    let episode_db_id: i64 = db.connection().query_row(
        "SELECT id FROM episode WHERE media_id = ?1 AND remote_id = ?2",
        rusqlite::params![media_id, episode.id],
        |r| r.get(0),
    )?;

    let (resume_position_ms, duration_ms): (i64, i64) = db
        .connection()
        .query_row(
            "SELECT position_ms, duration_ms FROM progress WHERE episode_id = ?1",
            [episode_db_id],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )
        .optional()?
        .unwrap_or((0, 0));

    let skip_mark = db
        .connection()
        .query_row(
            "SELECT intro_start_ms, intro_end_ms, outro_start_ms FROM skip_mark WHERE media_id = ?1",
            [media_id],
            |r| {
                Ok(SkipMark {
                    intro_start_ms: r.get(0)?,
                    intro_end_ms: r.get(1)?,
                    outro_start_ms: r.get(2)?,
                })
            },
        )
        .optional()?;

    // Priority 1: local downloaded file if present and exists on disk.
    let local_download: Option<(String, Option<String>, Option<String>)> = db
        .connection()
        .query_row(
            "SELECT path, quality, server FROM download
             WHERE episode_id = ?1 AND state = 'done' AND path IS NOT NULL
             ORDER BY finished_at DESC LIMIT 1",
            [episode_db_id],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )
        .optional()?;

    if let Some((path_str, quality, server)) = local_download {
        let local_path = Path::new(&path_str);
        if local_path.exists() {
            let kind = if path_str.to_ascii_lowercase().ends_with(".m3u8") {
                StreamKind::Hls
            } else {
                StreamKind::Mp4
            };
            let subtitles = discover_local_subtitles(local_path);
            let mut headers = Vec::new();
            if let Some(audio_path) = local_path.parent().map(|p| p.join("audio.m4a")) {
                if audio_path.is_file() {
                    headers.push((
                        "X-Lumen-Audio-Url".to_string(),
                        audio_path.to_string_lossy().to_string(),
                    ));
                }
            }
            let source = VideoSource {
                url: path_str,
                kind,
                quality,
                server: server.unwrap_or_else(|| "Offline lokal".to_string()),
                headers,
                subtitles,
            };
            return Ok(PlaybackResolution {
                origin: "local".to_string(),
                sources: vec![source],
                resume_position_ms,
                duration_ms,
                skip_mark,
                http_proxy: None,
            });
        }
    }

    // Priority 2: paired PC Hub streaming over LAN (via local loopback TLS relay).
    if let Some(source) = hub_lookup() {
        return Ok(PlaybackResolution {
            origin: "hub".to_string(),
            sources: vec![source],
            resume_position_ms,
            duration_ms,
            skip_mark,
            http_proxy: None,
        });
    }

    // Priority 3: online sources via extension videos().
    let mut sources: Vec<VideoSource> = extensions.call_extension(
        &media.source_id,
        "videos",
        &IdInput {
            id: episode.id.clone(),
        },
    )?;

    let cache_root = db_path
        .parent()
        .unwrap_or_else(|| Path::new("."))
        .join("cache");
    enrich_online_sources(extensions, &media.source_id, &cache_root, &mut sources);
    let http_proxy = extensions.net().playback_http_proxy();

    Ok(PlaybackResolution {
        origin: "online".to_string(),
        sources,
        resume_position_ms,
        duration_ms,
        skip_mark,
        http_proxy,
    })
}

/// Prepares online stream sources for `libmpv`:
/// 1. For the primary MP4 source, resolves a single clean `3xx` redirect via `lumen-net`
///    (using the extension's cookie jar + rustls) so `libmpv` connects straight to the media CDN
///    instead of getting intermittently dropped on an origin redirector.
/// 2. Attaches domain-scoped `Cookie` headers from the extension's cookie jar for each target URL.
fn enrich_online_sources(
    extensions: &ExtensionManager,
    ext_id: &str,
    cache_root: &Path,
    sources: &mut [VideoSource],
) {
    let net = extensions.net();
    if let Some(first) = sources.first_mut() {
        if first.kind == StreamKind::Mp4
            && (first.url.starts_with("http://") || first.url.starts_with("https://"))
        {
            let http_only: Vec<(String, String)> = first
                .headers
                .iter()
                .filter(|(k, _)| !k.to_ascii_lowercase().starts_with("x-lumen-"))
                .cloned()
                .collect();
            if let Some(direct_url) =
                net.resolve_redirect_for_extension(ext_id, &first.url, &http_only)
            {
                first.url = direct_url;
            }
        }
    }

    for src in sources.iter_mut() {
        if !(src.url.starts_with("http://") || src.url.starts_with("https://")) {
            continue;
        }
        let has_cookie = src
            .headers
            .iter()
            .any(|(k, _)| k.eq_ignore_ascii_case("cookie"));
        if !has_cookie {
            if let Some(cookie_hdr) = net.cookie_header_for_extension(ext_id, &src.url) {
                src.headers.push(("Cookie".to_string(), cookie_hdr));
            }
        }
        if !src.subtitles.is_empty() {
            src.subtitles = src
                .subtitles
                .iter()
                .filter_map(|sub| subtitle::materialize_subtitle(cache_root, net, ext_id, sub))
                .collect();
        }
    }
}

fn discover_local_subtitles(media_file: &Path) -> Vec<Subtitle> {
    let Some(parent) = media_file.parent() else {
        return Vec::new();
    };
    let Ok(entries) = std::fs::read_dir(parent) else {
        return Vec::new();
    };
    let mut subs = Vec::new();
    for entry in entries.flatten() {
        let p = entry.path();
        if !p.is_file() {
            continue;
        }
        let ext = p
            .extension()
            .and_then(|e| e.to_str())
            .map(|e| e.to_ascii_lowercase())
            .unwrap_or_default();
        if !matches!(ext.as_str(), "vtt" | "srt" | "ass") {
            continue;
        }
        let stem = p
            .file_stem()
            .and_then(|s| s.to_str())
            .unwrap_or("sub")
            .to_string();
        let lang = stem.rsplit('_').next().unwrap_or("und").to_string();
        subs.push(Subtitle {
            url: p.to_string_lossy().to_string(),
            lang: lang.clone(),
            label: format!("Offline ({lang})"),
            format: ext,
        });
    }
    subs
}

pub fn save_progress(
    db_path: &Path,
    media: &MediaRef,
    episode: &Episode,
    position_ms: i64,
    duration_ms: i64,
    device_id: &str,
) -> Result<(), CoreError> {
    let mut media_with_dur = media.clone();
    if media_with_dur.duration.is_none() && duration_ms > 0 {
        media_with_dur.duration = library::format_duration_ms(duration_ms);
    }
    let media_id = library::upsert_media(db_path, &media_with_dur, None)?;
    library::upsert_episodes(db_path, media_id, std::slice::from_ref(episode))?;

    let db = Database::open(db_path)?;
    let episode_db_id: i64 = db.connection().query_row(
        "SELECT id FROM episode WHERE media_id = ?1 AND remote_id = ?2",
        rusqlite::params![media_id, episode.id],
        |r| r.get(0),
    )?;

    let ts = now_ms();
    let clamped_pos = position_ms.max(0);
    let clamped_dur = duration_ms.max(0);
    let existing_dur: i64 = if clamped_dur == 0 {
        db.connection()
            .query_row(
                "SELECT duration_ms FROM progress WHERE episode_id = ?1",
                [episode_db_id],
                |r| r.get(0),
            )
            .optional()?
            .unwrap_or(0)
    } else {
        clamped_dur
    };
    let effective_dur = clamped_dur.max(existing_dur);
    let completed = if crate::settings::is_completed_for_kind(
        db_path,
        media.kind,
        clamped_pos,
        effective_dur,
    ) {
        1i64
    } else {
        0i64
    };

    db.connection().execute(
        "INSERT INTO progress (episode_id, position_ms, duration_ms, completed, updated_at)
         VALUES (?1, ?2, ?3, ?4, ?5)
         ON CONFLICT(episode_id) DO UPDATE SET
           position_ms = excluded.position_ms,
           duration_ms = CASE WHEN excluded.duration_ms > 0 THEN excluded.duration_ms ELSE progress.duration_ms END,
           completed = excluded.completed,
           updated_at = excluded.updated_at",
        rusqlite::params![episode_db_id, clamped_pos, clamped_dur, completed, ts],
    )?;

    db.connection().execute(
        "UPDATE library_entry SET last_watched_at = ?1 WHERE media_id = ?2",
        rusqlite::params![ts, media_id],
    )?;

    // Coalesce recent history rows for the same episode so periodic 10s saves don't flood history.
    let recent_history_id: Option<i64> = db
        .connection()
        .query_row(
            "SELECT id FROM history
             WHERE episode_id = ?1 AND watched_at >= ?2
             ORDER BY watched_at DESC LIMIT 1",
            rusqlite::params![episode_db_id, ts - HISTORY_COALESCE_WINDOW_MS],
            |r| r.get(0),
        )
        .optional()?;

    if let Some(hid) = recent_history_id {
        db.connection().execute(
            "UPDATE history SET position_ms = ?1, watched_at = ?2 WHERE id = ?3",
            rusqlite::params![clamped_pos, ts, hid],
        )?;
    } else {
        db.connection().execute(
            "INSERT INTO history (media_id, episode_id, position_ms, watched_at, device_id)
             VALUES (?1, ?2, ?3, ?4, ?5)",
            rusqlite::params![media_id, episode_db_id, clamped_pos, ts, device_id],
        )?;
    }

    Ok(())
}

pub fn save_skip_mark(
    db_path: &Path,
    source_id: &str,
    remote_id: &str,
    intro_start_ms: Option<i64>,
    intro_end_ms: Option<i64>,
    outro_start_ms: Option<i64>,
) -> Result<(), CoreError> {
    let db = Database::open(db_path)?;
    let media_id: i64 = db
        .connection()
        .query_row(
            "SELECT id FROM media WHERE source_id = ?1 AND remote_id = ?2",
            rusqlite::params![source_id, remote_id],
            |r| r.get(0),
        )
        .optional()?
        .ok_or_else(|| CoreError::Message("media belum tersimpan di database".to_string()))?;

    let ts = now_ms();
    db.connection().execute(
        "INSERT INTO skip_mark (media_id, intro_start_ms, intro_end_ms, outro_start_ms, updated_at)
         VALUES (?1, ?2, ?3, ?4, ?5)
         ON CONFLICT(media_id) DO UPDATE SET
           intro_start_ms = COALESCE(excluded.intro_start_ms, skip_mark.intro_start_ms),
           intro_end_ms = COALESCE(excluded.intro_end_ms, skip_mark.intro_end_ms),
           outro_start_ms = COALESCE(excluded.outro_start_ms, skip_mark.outro_start_ms),
           updated_at = excluded.updated_at",
        rusqlite::params![media_id, intro_start_ms, intro_end_ms, outro_start_ms, ts],
    )?;
    Ok(())
}

pub fn get_skip_mark(
    db_path: &Path,
    source_id: &str,
    remote_id: &str,
) -> Result<Option<SkipMark>, CoreError> {
    let db = Database::open(db_path)?;
    let mark = db
        .connection()
        .query_row(
            "SELECT s.intro_start_ms, s.intro_end_ms, s.outro_start_ms
             FROM skip_mark s
             INNER JOIN media m ON m.id = s.media_id
             WHERE m.source_id = ?1 AND m.remote_id = ?2",
            rusqlite::params![source_id, remote_id],
            |r| {
                Ok(SkipMark {
                    intro_start_ms: r.get(0)?,
                    intro_end_ms: r.get(1)?,
                    outro_start_ms: r.get(2)?,
                })
            },
        )
        .optional()?;
    Ok(mark)
}

#[cfg(test)]
mod tests {
    use super::*;
    use lumen_model::MediaKind;
    use tempfile::TempDir;

    fn sample_media() -> MediaRef {
        MediaRef {
            source_id: "otakudesu".to_string(),
            id: "sayonara-lara-sub-indo".to_string(),
            kind: MediaKind::Anime,
            title: "Sayonara Lara".to_string(),
            cover_url: None,
            url: "https://otakudesu.blog/anime/sayonara-lara-sub-indo/".to_string(),
            duration: None,
        }
    }

    #[test]
    fn saves_progress_history_skip_mark_and_prefers_local_download() {
        let tmp = TempDir::new().expect("temp dir");
        let mgr = ExtensionManager::new(tmp.path()).expect("mgr");
        let db_path = tmp.path().join("lumen.db");
        let media = sample_media();
        let ep1 = Episode {
            id: "ep-1".to_string(),
            number: 1.0,
            title: Some("Episode 1".to_string()),
            released_at: None,
        };
        let ep2 = Episode {
            id: "ep-2".to_string(),
            number: 2.0,
            title: Some("Episode 2".to_string()),
            released_at: None,
        };

        // 1. Save progress halfway through Ep 1 (6m 00s of 24m 00s).
        save_progress(&db_path, &media, &ep1, 360_000, 1_440_000, "pc-local")
            .expect("save progress");
        // Second periodic save coalesces into 1 history row.
        save_progress(&db_path, &media, &ep1, 370_000, 1_440_000, "pc-local")
            .expect("save progress 2");

        let cont = library::continue_watching(&db_path, MediaKind::Anime).expect("continue");
        assert_eq!(cont.len(), 1);
        assert_eq!(cont[0].position_ms, 370_000);

        let hist = library::local_history(&db_path, MediaKind::Anime, 1).expect("history");
        assert_eq!(hist.len(), 1);
        assert_eq!(hist[0].position_ms, 370_000);

        // 2. Save intro skip mark on Ep 1 -> must be returned on Ep 2!
        save_skip_mark(
            &db_path,
            &media.source_id,
            &media.id,
            Some(90_000),
            Some(175_000),
            None,
        )
        .expect("save skip");

        // 3. Seed a real local file + companion DASH audio for Ep 2 and verify resolve_playback picks both offline!
        let ep2_dir = tmp.path().join("ep2_dir");
        std::fs::create_dir_all(&ep2_dir).expect("mkdir");
        let local_file = ep2_dir.join("video.mp4");
        let local_audio = ep2_dir.join("audio.m4a");
        std::fs::write(&local_file, b"fake mp4").expect("write file");
        std::fs::write(&local_audio, b"fake m4a").expect("write audio");
        let mid = library::upsert_media(&db_path, &media, None).expect("mid");
        library::upsert_episodes(&db_path, mid, std::slice::from_ref(&ep2)).expect("upsert ep2");
        let db = Database::open(&db_path).expect("db");
        let ep2_db_id: i64 = db
            .connection()
            .query_row(
                "SELECT id FROM episode WHERE media_id = ?1 AND remote_id = 'ep-2'",
                [mid],
                |r| r.get(0),
            )
            .expect("ep2 id");
        db.connection()
            .execute(
                "INSERT INTO download (episode_id, location, state, quality, server, path, created_at, finished_at)
                 VALUES (?1, 'pc', 'done', '720p', 'odstream', ?2, 1000, 2000)",
                rusqlite::params![ep2_db_id, local_file.to_string_lossy().to_string()],
            )
            .expect("insert done download");

        let resolved = resolve_playback(&db_path, &mgr, &media, &ep2).expect("resolve local");
        assert_eq!(resolved.origin, "local");
        assert_eq!(resolved.sources.len(), 1);
        assert_eq!(resolved.sources[0].url, local_file.to_string_lossy());
        assert!(resolved.sources[0]
            .headers
            .iter()
            .any(|(k, v)| k == "X-Lumen-Audio-Url" && v == &local_audio.to_string_lossy()));
        let mark = resolved.skip_mark.expect("skip mark preserved for ep2");
        assert_eq!(mark.intro_start_ms, Some(90_000));
        assert_eq!(mark.intro_end_ms, Some(175_000));
    }

    #[test]
    fn auto_marks_anime_and_film_completed_at_configured_threshold_without_affecting_video() {
        let tmp = TempDir::new().expect("temp dir");
        let db_path = tmp.path().join("lumen.db");

        let anime = sample_media();
        let film = MediaRef {
            source_id: "ngefilm21".to_string(),
            id: "film-1".to_string(),
            kind: MediaKind::Film,
            title: "Film Uji".to_string(),
            cover_url: None,
            url: "https://ngefilm21.test/film-1".to_string(),
            duration: None,
        };
        let video = MediaRef {
            source_id: "bilibili".to_string(),
            id: "vid-1".to_string(),
            kind: MediaKind::Video,
            title: "Video Uji".to_string(),
            cover_url: None,
            url: "https://bilibili.tv/id/video/1".to_string(),
            duration: None,
        };
        let ep1 = Episode {
            id: "ep-1".to_string(),
            number: 1.0,
            title: Some("Episode 1".to_string()),
            released_at: None,
        };
        let ep2 = Episode {
            id: "ep-2".to_string(),
            number: 2.0,
            title: Some("Episode 2".to_string()),
            released_at: None,
        };
        let film_ep = Episode {
            id: "film-1".to_string(),
            number: 1.0,
            title: Some("Film Uji".to_string()),
            released_at: None,
        };
        let video_ep = Episode {
            id: "vid-1".to_string(),
            number: 1.0,
            title: Some("Video Uji".to_string()),
            released_at: None,
        };

        // Default threshold is 90%: watching 65% of Anime/Film/Video is NOT completed yet.
        save_progress(&db_path, &anime, &ep1, 650_000, 1_000_000, "pc").expect("anime ep1");
        save_progress(&db_path, &anime, &ep2, 400_000, 1_000_000, "pc").expect("anime ep2");
        save_progress(&db_path, &film, &film_ep, 650_000, 1_000_000, "pc").expect("film");
        save_progress(&db_path, &video, &video_ep, 650_000, 1_000_000, "pc").expect("video");

        let anime_prog = library::get_media_episode_progress(&db_path, &anime.source_id, &anime.id)
            .expect("anime prog");
        assert_eq!(anime_prog.len(), 2);
        assert_eq!(anime_prog[0].progress_percent, 65);
        assert!(!anime_prog[0].completed);
        assert_eq!(anime_prog[1].progress_percent, 40);
        assert!(!anime_prog[1].completed);

        // Lower threshold to 60%: existing 65% anime & film immediately flip to completed,
        // 40% anime stays incomplete, and 65% video stays incomplete (video threshold stays 90%).
        crate::settings::set_setting(&db_path, "player_complete_threshold", "60").expect("set 60");

        let anime_prog = library::get_media_episode_progress(&db_path, &anime.source_id, &anime.id)
            .expect("anime prog 60");
        assert!(anime_prog[0].completed);
        assert!(!anime_prog[1].completed);

        let film_prog = library::get_media_episode_progress(&db_path, &film.source_id, &film.id)
            .expect("film prog 60");
        assert!(film_prog[0].completed);

        let video_prog = library::get_media_episode_progress(&db_path, &video.source_id, &video.id)
            .expect("video prog 60");
        assert!(!video_prog[0].completed);

        // Continue watching for anime should now only contain ep2 (40%), NOT completed ep1 (65%).
        let cont = library::continue_watching(&db_path, MediaKind::Anime).expect("cont");
        assert_eq!(cont.len(), 1);
        assert_eq!(cont[0].episode_id, "ep-2");

        // Raise threshold back to 80%: 65% anime ep1 becomes incomplete again.
        crate::settings::set_setting(&db_path, "player_complete_threshold", "80").expect("set 80");
        let anime_prog = library::get_media_episode_progress(&db_path, &anime.source_id, &anime.id)
            .expect("anime prog 80");
        assert!(!anime_prog[0].completed);
    }
}
