pub const MINUTE_MS: i64 = 60_000;
pub const HOUR_MS: i64 = 60 * MINUTE_MS;
pub const DAY_MS: i64 = 24 * HOUR_MS;
pub const WEEK_MS: i64 = 7 * DAY_MS;
pub const MINUTES_PER_DAY: i64 = 1_440;
pub const MINUTES_PER_WEEK: i64 = 7 * MINUTES_PER_DAY;

/// Unix epoch (1970-01-01 00:00 UTC) was a Thursday (index 3 when Monday = 0).
const EPOCH_WEEKDAY_MON0: i64 = 3;

const WINDOW_HALF_MS: i64 = 3 * HOUR_MS;
const POLL_WINDOW_MS: i64 = 20 * MINUTE_MS;
const POLL_OUTSIDE_MS: i64 = 5 * HOUR_MS;
const POLL_LATE_MS: i64 = 4 * HOUR_MS;
const POLL_HIATUS_MS: i64 = 24 * HOUR_MS;
const LATE_THRESHOLD_MS: i64 = 12 * HOUR_MS;
const HIATUS_CYCLES: i64 = 3;
const MIN_GAP_BEFORE_NEXT_CYCLE_MS: i64 = 3 * DAY_MS;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ScheduleStatus {
    OnTime,
    Late,
    Hiatus,
}

impl ScheduleStatus {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::OnTime => "on_time",
            Self::Late => "late",
            Self::Hiatus => "hiatus",
        }
    }

    pub fn parse(raw: &str) -> Self {
        match raw {
            "late" => Self::Late,
            "hiatus" => Self::Hiatus,
            _ => Self::OnTime,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Prediction {
    /// 0 = Senin .. 6 = Minggu (in the requested timezone offset, or UTC when offset = 0).
    pub weekday: i64,
    /// 0..=1439 minute within the day.
    pub minute: i64,
    /// 0.0..=1.0 confidence score derived from sample count and MAD consistency.
    pub confidence: f64,
}

/// Converts a UTC epoch timestamp (ms) into `(weekday 0=Mon..6=Sun, minute_of_day 0..=1439)`
/// after applying `tz_offset_minutes`.
pub fn timestamp_to_week_slot(ts_ms: i64, tz_offset_minutes: i32) -> (i64, i64) {
    let local_min = (ts_ms + i64::from(tz_offset_minutes) * MINUTE_MS).div_euclid(MINUTE_MS);
    let days_since_epoch = local_min.div_euclid(MINUTES_PER_DAY);
    let minute_of_day = local_min.rem_euclid(MINUTES_PER_DAY);
    let weekday = (days_since_epoch + EPOCH_WEEKDAY_MON0).rem_euclid(7);
    (weekday, minute_of_day)
}

pub fn minute_of_week(ts_ms: i64, tz_offset_minutes: i32) -> i64 {
    let (wd, min) = timestamp_to_week_slot(ts_ms, tz_offset_minutes);
    wd * MINUTES_PER_DAY + min
}

/// Computes the circular median release weekday & minute from the last 3–5 observations.
/// Tolerates outliers (e.g. a single delayed release in the week) and Sunday↔Monday wrap-around.
/// If `official_hint` is supplied and fewer than 3 observations exist, prefers `official_hint`.
pub fn predict_from_observations(
    detected_at_ms: &[i64],
    official_hint: Option<(i64, i64)>,
    tz_offset_minutes: i32,
) -> Option<Prediction> {
    if detected_at_ms.is_empty() {
        return official_hint.map(|(wd, min)| Prediction {
            weekday: wd.rem_euclid(7),
            minute: min.rem_euclid(MINUTES_PER_DAY),
            confidence: 0.75,
        });
    }

    // Use up to 5 most recent timestamps (caller may pass newest-first or unsorted).
    let mut recent = detected_at_ms.to_vec();
    recent.sort_unstable_by(|a, b| b.cmp(a));
    recent.truncate(5);

    if recent.len() < 3 {
        if let Some((wd, min)) = official_hint {
            return Some(Prediction {
                weekday: wd.rem_euclid(7),
                minute: min.rem_euclid(MINUTES_PER_DAY),
                confidence: 0.85,
            });
        }
    }

    let pts: Vec<i64> = recent
        .iter()
        .map(|&ts| minute_of_week(ts, tz_offset_minutes))
        .collect();

    // Find anchor minimizing total circular L1 distance to handle week boundary wrap-around.
    let half = MINUTES_PER_WEEK / 2;
    let anchor = *pts
        .iter()
        .min_by_key(|&&cand| {
            pts.iter()
                .map(|&p| circular_delta(p, cand, MINUTES_PER_WEEK).abs())
                .sum::<i64>()
        })
        .unwrap_or(&pts[0]);

    let mut shifted: Vec<i64> = pts
        .iter()
        .map(|&p| {
            let d = circular_delta(p, anchor, MINUTES_PER_WEEK);
            anchor + d.clamp(-half, half)
        })
        .collect();
    shifted.sort_unstable();

    let n = shifted.len();
    let med_shifted = if n % 2 == 1 {
        shifted[n / 2]
    } else {
        (shifted[n / 2 - 1] + shifted[n / 2]) / 2
    };
    let med_week = med_shifted.rem_euclid(MINUTES_PER_WEEK);

    let mut abs_devs: Vec<i64> = shifted.iter().map(|&v| (v - med_shifted).abs()).collect();
    abs_devs.sort_unstable();
    let mad = abs_devs[abs_devs.len() / 2] as f64;

    let count_factor = (n as f64 / 5.0).min(1.0);
    let consistency = if mad <= 30.0 {
        1.0
    } else if mad >= 720.0 {
        0.25
    } else {
        1.0 - ((mad - 30.0) / (720.0 - 30.0)) * 0.75
    };
    let confidence = (count_factor * consistency).clamp(0.15, 0.99);

    Some(Prediction {
        weekday: med_week / MINUTES_PER_DAY,
        minute: med_week % MINUTES_PER_DAY,
        confidence,
    })
}

fn circular_delta(value: i64, center: i64, period: i64) -> i64 {
    let half = period / 2;
    (value - center + half).rem_euclid(period) - half
}

/// Finds the first occurrence of `(weekday, minute)` strictly after `after_ms`.
pub fn next_slot_after(after_ms: i64, weekday: i64, minute: i64, tz_offset_minutes: i32) -> i64 {
    let target_mow = weekday.rem_euclid(7) * MINUTES_PER_DAY + minute.rem_euclid(MINUTES_PER_DAY);
    let cur_mow = minute_of_week(after_ms, tz_offset_minutes);
    let mut delta_min = (target_mow - cur_mow).rem_euclid(MINUTES_PER_WEEK);
    if delta_min == 0 {
        delta_min = MINUTES_PER_WEEK;
    }
    let aligned_base = after_ms - after_ms.rem_euclid(MINUTE_MS);
    aligned_base + delta_min * MINUTE_MS
}

/// Computes the expected next release timestamp based on the last detected release
/// (or `now_ms` if no observation exists yet).
pub fn expected_release_ms(
    last_release_ms: Option<i64>,
    prediction: Prediction,
    now_ms: i64,
    tz_offset_minutes: i32,
) -> i64 {
    let base = match last_release_ms {
        Some(ts) => ts + MIN_GAP_BEFORE_NEXT_CYCLE_MS,
        None => now_ms,
    };
    next_slot_after(
        base,
        prediction.weekday,
        prediction.minute,
        tz_offset_minutes,
    )
}

pub fn evaluate_status(now_ms: i64, expected_ms: Option<i64>) -> ScheduleStatus {
    let Some(exp) = expected_ms else {
        return ScheduleStatus::OnTime;
    };
    let overdue = now_ms - exp;
    if overdue >= HIATUS_CYCLES * WEEK_MS {
        ScheduleStatus::Hiatus
    } else if overdue >= LATE_THRESHOLD_MS {
        ScheduleStatus::Late
    } else {
        ScheduleStatus::OnTime
    }
}

/// Computes `next_check_at` (epoch ms) according to smart polling rules (ARCHITECTURE §10):
/// - `hiatus` → every 24h
/// - inside ±3h window around expected release → every 20m (15–30m band)
/// - `late` (outside initial ±3h window) → every 4h (4–6h band)
/// - outside ±3h window (`on_time`) → every 5h (clamped to enter the -3h window on time)
pub fn compute_next_check_at(now_ms: i64, status: ScheduleStatus, expected_ms: Option<i64>) -> i64 {
    if status == ScheduleStatus::Hiatus {
        return now_ms + POLL_HIATUS_MS;
    }
    if let Some(exp) = expected_ms {
        if (now_ms - exp).abs() <= WINDOW_HALF_MS {
            return now_ms + POLL_WINDOW_MS;
        }
        if status == ScheduleStatus::Late {
            return now_ms + POLL_LATE_MS;
        }
        let window_start = exp - WINDOW_HALF_MS;
        let regular = now_ms + POLL_OUTSIDE_MS;
        if window_start > now_ms && window_start < regular {
            return window_start.max(now_ms + POLL_WINDOW_MS);
        }
        return regular;
    }
    now_ms + POLL_OUTSIDE_MS
}

pub fn weekday_name_id(weekday: i64) -> &'static str {
    match weekday.rem_euclid(7) {
        0 => "Senin",
        1 => "Selasa",
        2 => "Rabu",
        3 => "Kamis",
        4 => "Jumat",
        5 => "Sabtu",
        _ => "Minggu",
    }
}

pub fn parse_weekday_id(raw: &str) -> Option<i64> {
    let lower = raw.trim().to_ascii_lowercase();
    if lower.starts_with("sen") || lower.starts_with("mon") {
        Some(0)
    } else if lower.starts_with("sel") || lower.starts_with("tue") {
        Some(1)
    } else if lower.starts_with("rab") || lower.starts_with("wed") {
        Some(2)
    } else if lower.starts_with("kam") || lower.starts_with("thu") {
        Some(3)
    } else if lower.starts_with("jum") || lower.starts_with("fri") {
        Some(4)
    } else if lower.starts_with("sab") || lower.starts_with("sat") {
        Some(5)
    } else if lower.starts_with("min") || lower.starts_with("sun") || lower.starts_with("ahad") {
        Some(6)
    } else {
        None
    }
}
