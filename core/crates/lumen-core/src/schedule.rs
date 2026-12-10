use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, RwLock};
use std::time::Duration;

use lumen_model::{Episode, IdInput};
use lumen_schedule::{
    ingest_hub_updates, observe_episodes, poll_due_titles, EpisodeFetcher, HubReleaseUpdate,
    ScheduleNotification, SystemClock,
};

use crate::extensions::ExtensionManager;
use crate::hub::HubClientState;
use crate::settings;

const DESKTOP_TIMER_TICK_SECS: u64 = 10 * 60;

pub struct ExtEpisodeFetcher(pub Arc<ExtensionManager>);

impl EpisodeFetcher for ExtEpisodeFetcher {
    fn fetch_episodes(&self, source_id: &str, remote_id: &str) -> Result<Vec<Episode>, String> {
        self.0
            .call_extension(
                source_id,
                "episodes",
                &IdInput {
                    id: remote_id.to_string(),
                },
            )
            .map_err(|e| e.to_string())
    }
}

pub struct SchedulePoller {
    stop: Arc<AtomicBool>,
    pending: Arc<Mutex<Vec<ScheduleNotification>>>,
}

impl SchedulePoller {
    pub fn start_desktop(db_path: PathBuf, extensions: Arc<ExtensionManager>) -> Self {
        let stop = Arc::new(AtomicBool::new(false));
        let pending = Arc::new(Mutex::new(Vec::new()));

        let enabled = !cfg!(target_os = "android")
            && std::env::var("LUMEN_DISABLE_SCHEDULE").ok().as_deref() != Some("1");

        if enabled {
            let stop_bg = Arc::clone(&stop);
            let pending_bg = Arc::clone(&pending);
            std::thread::spawn(move || {
                // Sleep in short slices so shutdown returns promptly.
                let mut elapsed = 0u64;
                while !stop_bg.load(Ordering::SeqCst) {
                    std::thread::sleep(Duration::from_secs(2));
                    elapsed += 2;
                    if elapsed < DESKTOP_TIMER_TICK_SECS {
                        continue;
                    }
                    elapsed = 0;
                    let all = settings::get_all_settings(&db_path).unwrap_or_default();
                    let notif_new = all.get("notif_new_episode").is_none_or(|v| v == "true");
                    let notif_late = all.get("notif_late").is_some_and(|v| v == "true");
                    let tz = all
                        .get("tz_offset_minutes")
                        .and_then(|v| v.parse::<i32>().ok())
                        .unwrap_or(420);
                    let fetcher = ExtEpisodeFetcher(Arc::clone(&extensions));
                    if let Ok(emitted) = poll_due_titles(
                        &db_path,
                        &fetcher,
                        &SystemClock,
                        tz,
                        notif_new,
                        notif_late,
                        false,
                    ) {
                        if !emitted.is_empty() {
                            if let Ok(mut guard) = pending_bg.lock() {
                                guard.extend(emitted);
                            }
                        }
                    }
                }
            });
        }

        Self { stop, pending }
    }

    pub fn push(&self, items: Vec<ScheduleNotification>) {
        if items.is_empty() {
            return;
        }
        if let Ok(mut guard) = self.pending.lock() {
            guard.extend(items);
        }
    }

    pub fn drain(&self) -> Vec<ScheduleNotification> {
        self.pending
            .lock()
            .map(|mut g| std::mem::take(&mut *g))
            .unwrap_or_default()
    }

    pub fn shutdown(&self) {
        self.stop.store(true, Ordering::SeqCst);
    }
}

impl Drop for SchedulePoller {
    fn drop(&mut self) {
        self.shutdown();
    }
}

pub fn record_observed_episodes(
    db_path: &Path,
    source_id: &str,
    remote_id: &str,
    episodes: &[Episode],
) {
    let all = settings::get_all_settings(db_path).unwrap_or_default();
    let tz = all
        .get("tz_offset_minutes")
        .and_then(|v| v.parse::<i32>().ok())
        .unwrap_or(420);
    let _ = observe_episodes(db_path, source_id, remote_id, episodes, &SystemClock, tz);
}

/// Polls for schedule updates, preferring a paired PC Hub (`GET /v1/schedule/updates`) when on
/// the same LAN so mobile doesn't duplicate website scraping.
pub fn poll_now(
    db_path: &Path,
    extensions: &Arc<ExtensionManager>,
    hub_client: &RwLock<Option<HubClientState>>,
    tz_offset_minutes: i32,
    force_all: bool,
) -> Result<Vec<ScheduleNotification>, String> {
    let _ = settings::set_setting(db_path, "tz_offset_minutes", &tz_offset_minutes.to_string());
    let all = settings::get_all_settings(db_path).unwrap_or_default();
    let notif_new = all.get("notif_new_episode").is_none_or(|v| v == "true");
    let notif_late = all.get("notif_late").is_some_and(|v| v == "true");

    // On mobile/client, try PC Hub updates first when paired and reachable.
    let active_hub = hub_client
        .read()
        .ok()
        .and_then(|g| g.as_ref().map(|s| s.client.clone()));
    if let Some(cli) = active_hub {
        let since = all
            .get("hub_schedule_since_ms")
            .and_then(|v| v.parse::<i64>().ok())
            .unwrap_or(0);
        if let Ok(remote_updates) = cli.schedule_updates(since) {
            let max_ts = remote_updates
                .iter()
                .map(|u| u.detected_at)
                .max()
                .unwrap_or(since);
            let mapped: Vec<HubReleaseUpdate> = remote_updates
                .into_iter()
                .map(|u| HubReleaseUpdate {
                    source_id: u.source_id,
                    media_id: u.media_id,
                    episode_number: u.episode_number,
                    detected_at: u.detected_at,
                })
                .collect();
            let alerts =
                ingest_hub_updates(db_path, &mapped, &SystemClock, tz_offset_minutes, notif_new)
                    .map_err(|e| e.to_string())?;
            let _ = settings::set_setting(db_path, "hub_schedule_since_ms", &max_ts.to_string());
            if !force_all {
                return Ok(alerts);
            }
        }
    }

    let fetcher = ExtEpisodeFetcher(Arc::clone(extensions));
    poll_due_titles(
        db_path,
        &fetcher,
        &SystemClock,
        tz_offset_minutes,
        notif_new,
        notif_late,
        force_all,
    )
    .map_err(|e| e.to_string())
}
