pub mod clock;
pub mod predict;

use std::collections::HashSet;
use std::path::Path;

use lumen_db::Database;
use lumen_model::{Episode, MediaKind, MediaRef};
use rusqlite::{Connection, OptionalExtension};
use serde::{Deserialize, Serialize};
use thiserror::Error;

pub use clock::{Clock, FakeClock, SystemClock};
pub use predict::{
    compute_next_check_at, evaluate_status, expected_release_ms, parse_weekday_id,
    predict_from_observations, weekday_name_id, Prediction, ScheduleStatus,
};

#[derive(Debug, Error)]
pub enum ScheduleError {
    #[error("kesalahan basis data: {0}")]
    Db(#[from] lumen_db::DbError),
    #[error("kesalahan SQLite: {0}")]
    Sqlite(#[from] rusqlite::Error),
    #[error("{0}")]
    Message(String),
}

pub trait EpisodeFetcher {
    fn fetch_episodes(&self, source_id: &str, remote_id: &str) -> Result<Vec<Episode>, String>;
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ScheduleNotification {
    /// `"new_episode"` or `"late"`.
    pub kind: String,
    pub source_id: String,
    pub media_id: String,
    pub title: String,
    pub episode_number: Option<f32>,
    pub episode_title: Option<String>,
    pub detected_at: i64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ScheduleEntry {
    pub media: MediaRef,
    pub predicted_weekday: Option<i64>,
    pub predicted_minute: Option<i64>,
    pub confidence: f64,
    pub status: String,
    pub next_check_at: i64,
    pub last_episode_number: Option<f32>,
    pub last_detected_at: Option<i64>,
    pub expected_next_at: Option<i64>,
    pub observation_count: u32,
}

#[derive(Debug, Clone)]
pub struct HubReleaseUpdate {
    pub source_id: String,
    pub media_id: String,
    pub episode_number: f32,
    pub detected_at: i64,
}

/// Records newly seen episodes for a title if (and only if) it is saved in Library.
/// Baseline seeding (when the title previously had 0 known episodes) populates `episode`
/// and optional `released_at` observations without emitting fake `new_episode` alerts.
pub fn observe_episodes(
    db_path: &Path,
    source_id: &str,
    remote_id: &str,
    episodes: &[Episode],
    clock: &dyn Clock,
    tz_offset_minutes: i32,
) -> Result<Vec<ScheduleNotification>, ScheduleError> {
    let db = Database::open(db_path)?;
    let conn = db.connection();
    let row: Option<(i64, String)> = conn
        .query_row(
            "SELECT m.id, m.title FROM media m
             INNER JOIN library_entry le ON le.media_id = m.id
             WHERE m.source_id = ?1 AND m.remote_id = ?2",
            rusqlite::params![source_id, remote_id],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )
        .optional()?;
    let Some((media_id, title)) = row else {
        return Ok(Vec::new());
    };
    observe_for_media_id(
        conn,
        media_id,
        source_id,
        remote_id,
        &title,
        episodes,
        clock.now_ms(),
        tz_offset_minutes,
        false,
    )
}

#[allow(clippy::too_many_arguments)]
fn observe_for_media_id(
    conn: &Connection,
    media_id: i64,
    source_id: &str,
    remote_id: &str,
    title: &str,
    episodes: &[Episode],
    now_ms: i64,
    tz_offset_minutes: i32,
    emit_late: bool,
) -> Result<Vec<ScheduleNotification>, ScheduleError> {
    let mut existing_ids: HashSet<String> = HashSet::new();
    let mut prev_max_num: Option<f64> = None;
    {
        let mut stmt = conn.prepare("SELECT remote_id, number FROM episode WHERE media_id = ?1")?;
        let rows = stmt
            .query_map([media_id], |r| {
                Ok((r.get::<_, String>(0)?, r.get::<_, f64>(1)?))
            })?
            .collect::<Result<Vec<_>, _>>()?;
        for (eid, num) in rows {
            existing_ids.insert(eid);
            prev_max_num = Some(match prev_max_num {
                Some(m) => m.max(num),
                None => num,
            });
        }
    }

    let had_baseline = !existing_ids.is_empty();
    let mut notifications = Vec::new();
    let mut upsert_ep = conn.prepare(
        "INSERT INTO episode (media_id, remote_id, number, title, released_at)
         VALUES (?1, ?2, ?3, ?4, ?5)
         ON CONFLICT(media_id, remote_id) DO UPDATE SET
           number = excluded.number,
           title = COALESCE(excluded.title, episode.title),
           released_at = COALESCE(excluded.released_at, episode.released_at)",
    )?;
    let mut insert_obs = conn.prepare(
        "INSERT INTO release_observation (media_id, episode_number, detected_at)
         VALUES (?1, ?2, ?3)",
    )?;

    let mut newly_detected: Vec<&Episode> = Vec::new();
    for ep in episodes {
        let is_new_id = !existing_ids.contains(&ep.id);
        upsert_ep.execute(rusqlite::params![
            media_id,
            ep.id,
            f64::from(ep.number),
            ep.title,
            ep.released_at,
        ])?;
        if is_new_id {
            if !had_baseline {
                if let Some(rel_ts) = ep.released_at {
                    if !observation_exists(conn, media_id, f64::from(ep.number))? {
                        insert_obs.execute(rusqlite::params![
                            media_id,
                            f64::from(ep.number),
                            rel_ts
                        ])?;
                    }
                }
            } else if prev_max_num.is_none_or(|m| f64::from(ep.number) > m + 1e-4) {
                newly_detected.push(ep);
            }
        }
    }

    newly_detected.sort_by(|a, b| a.number.total_cmp(&b.number));
    for ep in newly_detected {
        if !observation_exists(conn, media_id, f64::from(ep.number))? {
            insert_obs.execute(rusqlite::params![media_id, f64::from(ep.number), now_ms])?;
        }
        notifications.push(ScheduleNotification {
            kind: "new_episode".to_string(),
            source_id: source_id.to_string(),
            media_id: remote_id.to_string(),
            title: title.to_string(),
            episode_number: Some(ep.number),
            episode_title: ep.title.clone(),
            detected_at: now_ms,
        });
    }

    let prev_status = conn
        .query_row(
            "SELECT status FROM schedule_state WHERE media_id = ?1",
            [media_id],
            |r| r.get::<_, String>(0),
        )
        .optional()?
        .map(|s| ScheduleStatus::parse(&s));

    let new_status = recompute_schedule_state(conn, media_id, now_ms, tz_offset_minutes, None)?;

    if emit_late
        && notifications.is_empty()
        && new_status == ScheduleStatus::Late
        && prev_status != Some(ScheduleStatus::Late)
    {
        notifications.push(ScheduleNotification {
            kind: "late".to_string(),
            source_id: source_id.to_string(),
            media_id: remote_id.to_string(),
            title: title.to_string(),
            episode_number: prev_max_num.map(|n| (n + 1.0) as f32),
            episode_title: None,
            detected_at: now_ms,
        });
    }

    Ok(notifications)
}

fn observation_exists(
    conn: &Connection,
    media_id: i64,
    ep_num: f64,
) -> Result<bool, ScheduleError> {
    let found: Option<i64> = conn
        .query_row(
            "SELECT 1 FROM release_observation
             WHERE media_id = ?1 AND ABS(episode_number - ?2) < 0.001
             LIMIT 1",
            rusqlite::params![media_id, ep_num],
            |r| r.get(0),
        )
        .optional()?;
    Ok(found.is_some())
}

pub fn recompute_schedule_state(
    conn: &Connection,
    media_id: i64,
    now_ms: i64,
    tz_offset_minutes: i32,
    official_hint: Option<(i64, i64)>,
) -> Result<ScheduleStatus, ScheduleError> {
    let mut stmt = conn.prepare(
        "SELECT detected_at FROM release_observation
         WHERE media_id = ?1
         ORDER BY detected_at DESC
         LIMIT 5",
    )?;
    let obs: Vec<i64> = stmt
        .query_map([media_id], |r| r.get(0))?
        .collect::<Result<Vec<_>, _>>()?;
    let last_ts = obs.first().copied();
    let pred = predict_from_observations(&obs, official_hint, tz_offset_minutes);
    let expected = pred.map(|p| expected_release_ms(last_ts, p, now_ms, tz_offset_minutes));
    let status = evaluate_status(now_ms, expected);
    let next_check = compute_next_check_at(now_ms, status, expected);

    conn.execute(
        "INSERT INTO schedule_state (media_id, predicted_weekday, predicted_minute, confidence, status, next_check_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6)
         ON CONFLICT(media_id) DO UPDATE SET
           predicted_weekday = excluded.predicted_weekday,
           predicted_minute = excluded.predicted_minute,
           confidence = excluded.confidence,
           status = excluded.status,
           next_check_at = excluded.next_check_at",
        rusqlite::params![
            media_id,
            pred.map(|p| p.weekday),
            pred.map(|p| p.minute),
            pred.map_or(0.0, |p| p.confidence),
            status.as_str(),
            next_check,
        ],
    )?;
    Ok(status)
}

/// Polls all due Library series (`kind = 'anime'` or multi-episode titles) using `fetcher`.
/// Notifications are emitted ONLY when a new episode is actually detected (or status transitions
/// to `late` while `notify_late` is true).
pub fn poll_due_titles(
    db_path: &Path,
    fetcher: &dyn EpisodeFetcher,
    clock: &dyn Clock,
    tz_offset_minutes: i32,
    notify_new_episode: bool,
    notify_late: bool,
    force_all: bool,
) -> Result<Vec<ScheduleNotification>, ScheduleError> {
    let now_ms = clock.now_ms();
    let db = Database::open(db_path)?;
    let conn = db.connection();

    let mut stmt = conn.prepare(
        "SELECT m.id, m.source_id, m.remote_id, m.title, m.details_json
         FROM library_entry le
         INNER JOIN media m ON m.id = le.media_id
         LEFT JOIN schedule_state ss ON ss.media_id = m.id
         LEFT JOIN extension ext ON ext.id = m.source_id
         WHERE m.kind = 'anime'
           AND COALESCE(ext.enabled, 1) = 1
           AND (?1 = 1 OR ss.next_check_at IS NULL OR ss.next_check_at <= ?2)",
    )?;
    let targets: Vec<(i64, String, String, String, Option<String>)> = stmt
        .query_map(rusqlite::params![i32::from(force_all), now_ms], |r| {
            Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    drop(stmt);

    let mut alerts = Vec::new();
    for (media_id, source_id, remote_id, title, details_json) in targets {
        if is_completed_series(details_json.as_deref()) {
            continue;
        }
        let Ok(episodes) = fetcher.fetch_episodes(&source_id, &remote_id) else {
            // Back off next check on transient extension error without firing false alerts.
            let _ = recompute_schedule_state(conn, media_id, now_ms, tz_offset_minutes, None);
            continue;
        };
        let emitted = observe_for_media_id(
            conn,
            media_id,
            &source_id,
            &remote_id,
            &title,
            &episodes,
            now_ms,
            tz_offset_minutes,
            notify_late,
        )?;
        for item in emitted {
            if item.kind == "new_episode" && !notify_new_episode {
                continue;
            }
            alerts.push(item);
        }
    }
    Ok(alerts)
}

/// Applies release observations fetched from a paired PC Hub (`GET /v1/schedule/updates`)
/// so Android reuses the PC's polling results while on the same LAN.
pub fn ingest_hub_updates(
    db_path: &Path,
    updates: &[HubReleaseUpdate],
    clock: &dyn Clock,
    tz_offset_minutes: i32,
    notify_new_episode: bool,
) -> Result<Vec<ScheduleNotification>, ScheduleError> {
    let now_ms = clock.now_ms();
    let db = Database::open(db_path)?;
    let conn = db.connection();
    let mut alerts = Vec::new();

    for u in updates {
        let row: Option<(i64, String)> = conn
            .query_row(
                "SELECT m.id, m.title FROM media m
                 INNER JOIN library_entry le ON le.media_id = m.id
                 WHERE m.source_id = ?1 AND m.remote_id = ?2",
                rusqlite::params![u.source_id, u.media_id],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .optional()?;
        let Some((media_id, title)) = row else {
            continue;
        };
        if observation_exists(conn, media_id, f64::from(u.episode_number))? {
            continue;
        }
        conn.execute(
            "INSERT INTO release_observation (media_id, episode_number, detected_at)
             VALUES (?1, ?2, ?3)",
            rusqlite::params![media_id, f64::from(u.episode_number), u.detected_at],
        )?;
        let _ = recompute_schedule_state(conn, media_id, now_ms, tz_offset_minutes, None);
        if notify_new_episode {
            alerts.push(ScheduleNotification {
                kind: "new_episode".to_string(),
                source_id: u.source_id.clone(),
                media_id: u.media_id.clone(),
                title,
                episode_number: Some(u.episode_number),
                episode_title: None,
                detected_at: u.detected_at,
            });
        }
    }
    Ok(alerts)
}

pub fn list_library_schedule(
    db_path: &Path,
    kind: MediaKind,
    clock: &dyn Clock,
    tz_offset_minutes: i32,
) -> Result<Vec<ScheduleEntry>, ScheduleError> {
    let now_ms = clock.now_ms();
    let db = Database::open(db_path)?;
    let conn = db.connection();

    let mut stmt = conn.prepare(
        "SELECT m.id, m.source_id, m.remote_id, m.title, m.cover_url, m.url, m.details_json,
                ss.predicted_weekday, ss.predicted_minute, ss.confidence, ss.status, ss.next_check_at,
                (SELECT MAX(e.number) FROM episode e WHERE e.media_id = m.id) AS last_ep,
                (SELECT MAX(r.detected_at) FROM release_observation r WHERE r.media_id = m.id) AS last_det,
                (SELECT COUNT(*) FROM release_observation r WHERE r.media_id = m.id) AS obs_cnt
         FROM library_entry le
         INNER JOIN media m ON m.id = le.media_id
         LEFT JOIN schedule_state ss ON ss.media_id = m.id
         WHERE m.kind = ?1
         ORDER BY COALESCE(ss.predicted_weekday, 99) ASC, COALESCE(ss.predicted_minute, 9999) ASC, m.title ASC",
    )?;

    let rows = stmt
        .query_map([kind.as_str()], |r| {
            Ok((
                r.get::<_, String>(1)?,
                r.get::<_, String>(2)?,
                r.get::<_, String>(3)?,
                r.get::<_, Option<String>>(4)?,
                r.get::<_, String>(5)?,
                r.get::<_, Option<String>>(6)?,
                r.get::<_, Option<i64>>(7)?,
                r.get::<_, Option<i64>>(8)?,
                r.get::<_, Option<f64>>(9)?,
                r.get::<_, Option<String>>(10)?,
                r.get::<_, Option<i64>>(11)?,
                r.get::<_, Option<f64>>(12)?,
                r.get::<_, Option<i64>>(13)?,
                r.get::<_, u32>(14)?,
            ))
        })?
        .collect::<Result<Vec<_>, _>>()?;

    let mut out = Vec::new();
    for (
        source_id,
        remote_id,
        title,
        cover_url,
        url,
        details_json,
        wd,
        min,
        conf,
        status_opt,
        next_check_opt,
        last_ep,
        last_det,
        obs_cnt,
    ) in rows
    {
        if is_completed_series(details_json.as_deref()) {
            continue;
        }
        let expected_next_at = match (wd, min) {
            (Some(w), Some(m)) => Some(expected_release_ms(
                last_det,
                Prediction {
                    weekday: w,
                    minute: m,
                    confidence: conf.unwrap_or(0.0),
                },
                now_ms,
                tz_offset_minutes,
            )),
            _ => None,
        };
        let computed_status = match expected_next_at {
            Some(exp) => evaluate_status(now_ms, Some(exp)).as_str().to_string(),
            None => status_opt.unwrap_or_else(|| "on_time".to_string()),
        };
        out.push(ScheduleEntry {
            media: MediaRef {
                source_id,
                id: remote_id,
                kind,
                title,
                cover_url,
                url,
                duration: None,
            },
            predicted_weekday: wd,
            predicted_minute: min,
            confidence: conf.unwrap_or(0.0),
            status: computed_status,
            next_check_at: next_check_opt.unwrap_or(now_ms),
            last_episode_number: last_ep.map(|v| v as f32),
            last_detected_at: last_det,
            expected_next_at,
            observation_count: obs_cnt,
        });
    }
    Ok(out)
}

fn is_completed_series(details_json: Option<&str>) -> bool {
    let Some(raw) = details_json else {
        return false;
    };
    let Ok(val) = serde_json::from_str::<serde_json::Value>(raw) else {
        return false;
    };
    let status = val
        .get("status")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    status.contains("completed") || status.contains("tamat") || status.contains("selesai")
}

#[cfg(test)]
mod tests {
    use std::sync::Mutex;

    use tempfile::TempDir;

    use super::predict::{DAY_MS, HOUR_MS, MINUTE_MS, WEEK_MS};
    use super::*;

    /// 2026-01-05 00:00:00 UTC was a Monday (weekday = 0).
    const MON_2026_01_05_UTC: i64 = 1_767_571_200_000;

    fn seed_library_anime(db_path: &Path, source_id: &str, remote_id: &str, title: &str) -> i64 {
        let db = Database::open(db_path).expect("open db");
        db.connection()
            .execute(
                "INSERT INTO media (source_id, remote_id, kind, title, url, updated_at)
                 VALUES (?1, ?2, 'anime', ?3, 'https://example.test/a', 1000)",
                rusqlite::params![source_id, remote_id, title],
            )
            .expect("insert media");
        let mid = db.connection().last_insert_rowid();
        db.connection()
            .execute(
                "INSERT INTO library_entry (media_id, added_at) VALUES (?1, 1000)",
                [mid],
            )
            .expect("insert library");
        mid
    }

    struct FakeExtension {
        episodes: Mutex<Vec<Episode>>,
    }

    impl EpisodeFetcher for FakeExtension {
        fn fetch_episodes(
            &self,
            _source_id: &str,
            _remote_id: &str,
        ) -> Result<Vec<Episode>, String> {
            Ok(self.episodes.lock().expect("lock").clone())
        }
    }

    #[test]
    fn predicts_median_weekday_minute_and_tolerates_single_late_outlier() {
        // Tuesday (weekday 1) at 21:00 UTC (minute 1260), 4 on-time releases + 1 outlier delayed by 36 hours (Thursday 09:00)!
        let tue_21 = MON_2026_01_05_UTC + DAY_MS + 21 * HOUR_MS;
        let observations = vec![
            tue_21,
            tue_21 + WEEK_MS + 5 * MINUTE_MS,
            tue_21 + 2 * WEEK_MS + 36 * HOUR_MS, // single late outlier (+36h)
            tue_21 + 3 * WEEK_MS - 3 * MINUTE_MS,
            tue_21 + 4 * WEEK_MS + 2 * MINUTE_MS,
        ];
        let pred = predict_from_observations(&observations, None, 0).expect("prediction");
        assert_eq!(
            pred.weekday, 1,
            "must still predict Tuesday despite outlier"
        );
        assert!(
            (pred.minute - 21 * 60).abs() <= 5,
            "predicted minute {} should stay near 21:00 (1260)",
            pred.minute
        );
        assert!(
            pred.confidence > 0.85,
            "high confidence: {}",
            pred.confidence
        );

        // Week wrap-around: Sunday 23:55 and Monday 00:05 cluster cleanly around midnight!
        let sun_2355 = MON_2026_01_05_UTC + 6 * DAY_MS + 23 * HOUR_MS + 55 * MINUTE_MS;
        let wrap_obs = vec![
            sun_2355,
            sun_2355 + WEEK_MS + 10 * MINUTE_MS,    // Mon 00:05
            sun_2355 + 2 * WEEK_MS + 8 * MINUTE_MS, // Mon 00:03
        ];
        let wrap_pred = predict_from_observations(&wrap_obs, None, 0).expect("wrap pred");
        assert_eq!(wrap_pred.weekday, 0); // Monday
        assert_eq!(wrap_pred.minute, 3); // 00:03
    }

    #[test]
    fn smart_polling_intervals_and_status_transitions_with_fake_clock() {
        let last_release = MON_2026_01_05_UTC + DAY_MS + 21 * HOUR_MS; // Tue 21:00
        let pred = Prediction {
            weekday: 1,
            minute: 21 * 60,
            confidence: 0.95,
        };
        let expected = expected_release_ms(Some(last_release), pred, last_release, 0);
        assert_eq!(expected, last_release + WEEK_MS);

        // Far before window (-2 days) -> 5h polling interval (inside 4–6h spec).
        let clock = FakeClock::new(expected - 2 * DAY_MS);
        let st_early = evaluate_status(clock.now_ms(), Some(expected));
        assert_eq!(st_early, ScheduleStatus::OnTime);
        let next_early = compute_next_check_at(clock.now_ms(), st_early, Some(expected));
        assert_eq!(next_early - clock.now_ms(), 5 * HOUR_MS);

        // Inside ±3h window (-1h before expected) -> 20m polling interval (inside 15–30m spec).
        clock.set_ms(expected - HOUR_MS);
        let st_win = evaluate_status(clock.now_ms(), Some(expected));
        assert_eq!(st_win, ScheduleStatus::OnTime);
        let next_win = compute_next_check_at(clock.now_ms(), st_win, Some(expected));
        assert_eq!(next_win - clock.now_ms(), 20 * MINUTE_MS);

        // +13h past expected release -> status becomes `late`, poll every 4h.
        clock.set_ms(expected + 13 * HOUR_MS);
        let st_late = evaluate_status(clock.now_ms(), Some(expected));
        assert_eq!(st_late, ScheduleStatus::Late);
        let next_late = compute_next_check_at(clock.now_ms(), st_late, Some(expected));
        assert_eq!(next_late - clock.now_ms(), 4 * HOUR_MS);

        // ≥3 missed weekly cycles without release -> status becomes `hiatus`, poll every 24h.
        clock.set_ms(expected + 3 * WEEK_MS + MINUTE_MS);
        let st_hiatus = evaluate_status(clock.now_ms(), Some(expected));
        assert_eq!(st_hiatus, ScheduleStatus::Hiatus);
        let next_hiatus = compute_next_check_at(clock.now_ms(), st_hiatus, Some(expected));
        assert_eq!(next_hiatus - clock.now_ms(), 24 * HOUR_MS);
    }

    #[test]
    fn notifications_fire_only_when_fake_extension_returns_new_episode() {
        let tmp = TempDir::new().expect("tmp");
        let db_path = tmp.path().join("sched.db");
        let mid = seed_library_anime(&db_path, "fake", "frieren", "Frieren");

        let tue_21 = MON_2026_01_05_UTC + DAY_MS + 21 * HOUR_MS;
        let initial_eps = vec![
            Episode {
                id: "ep-1".into(),
                number: 1.0,
                title: Some("Ep 1".into()),
                released_at: Some(tue_21),
            },
            Episode {
                id: "ep-2".into(),
                number: 2.0,
                title: Some("Ep 2".into()),
                released_at: Some(tue_21 + WEEK_MS),
            },
            Episode {
                id: "ep-3".into(),
                number: 3.0,
                title: Some("Ep 3".into()),
                released_at: Some(tue_21 + 2 * WEEK_MS),
            },
        ];

        let ext = FakeExtension {
            episodes: Mutex::new(initial_eps.clone()),
        };
        let clock = FakeClock::new(tue_21 + 2 * WEEK_MS + HOUR_MS);

        // 1. Baseline poll seeds episodes 1..3 with ZERO false notifications!
        let n0 = poll_due_titles(&db_path, &ext, &clock, 0, true, false, true).expect("poll 0");
        assert!(n0.is_empty(), "baseline must not fire new_episode alerts");

        // 2. Advance past predicted Ep 4 release (+14h overdue), extension STILL has only Ep 1..3.
        clock.set_ms(tue_21 + 3 * WEEK_MS + 14 * HOUR_MS);
        let n1 = poll_due_titles(&db_path, &ext, &clock, 0, true, false, true).expect("poll 1");
        assert!(
            n1.is_empty(),
            "prediction passing MUST NOT emit new_episode notification before release is observed"
        );

        let list = list_library_schedule(&db_path, MediaKind::Anime, &clock, 0).expect("list");
        assert_eq!(list.len(), 1);
        assert_eq!(list[0].status, "late");
        assert_eq!(list[0].predicted_weekday, Some(1));
        assert_eq!(list[0].observation_count, 3);

        // 3. Fake extension actually publishes Episode 4 -> notification fires EXACTLY ONCE!
        ext.episodes.lock().expect("lock").push(Episode {
            id: "ep-4".into(),
            number: 4.0,
            title: Some("Perjalanan Baru".into()),
            released_at: None,
        });
        clock.advance_ms(30 * MINUTE_MS);
        let n2 = poll_due_titles(&db_path, &ext, &clock, 0, true, false, true).expect("poll 2");
        assert_eq!(n2.len(), 1);
        assert_eq!(n2[0].kind, "new_episode");
        assert_eq!(n2[0].episode_number, Some(4.0));
        assert_eq!(n2[0].title, "Frieren");

        // 4. Subsequent poll with the same Ep 1..4 emits ZERO duplicate notifications!
        clock.advance_ms(20 * MINUTE_MS);
        let n3 = poll_due_titles(&db_path, &ext, &clock, 0, true, false, true).expect("poll 3");
        assert!(n3.is_empty());

        // 5. Verify release_observation count increased to 4.
        let cnt: i64 = Database::open(&db_path)
            .expect("db")
            .connection()
            .query_row(
                "SELECT COUNT(*) FROM release_observation WHERE media_id = ?1",
                [mid],
                |r| r.get(0),
            )
            .expect("cnt");
        assert_eq!(cnt, 4);
    }
}
