use std::cmp::Ordering;
use std::fmt;
use std::str::FromStr;
use std::sync::Mutex;

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Hlc {
    pub physical_ms: i64,
    pub counter: u32,
    pub device_id: String,
}

impl Hlc {
    pub fn new(physical_ms: i64, counter: u32, device_id: impl Into<String>) -> Self {
        Self {
            physical_ms: physical_ms.max(0),
            counter,
            device_id: device_id.into(),
        }
    }

    pub fn zero(device_id: impl Into<String>) -> Self {
        Self::new(0, 0, device_id)
    }
}

impl Ord for Hlc {
    fn cmp(&self, other: &Self) -> Ordering {
        self.physical_ms
            .cmp(&other.physical_ms)
            .then_with(|| self.counter.cmp(&other.counter))
            .then_with(|| self.device_id.cmp(&other.device_id))
    }
}

impl PartialOrd for Hlc {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

impl fmt::Display for Hlc {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(
            f,
            "{:016}-{:06}-{}",
            self.physical_ms.max(0),
            self.counter,
            self.device_id
        )
    }
}

impl FromStr for Hlc {
    type Err = String;

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        let mut parts = s.splitn(3, '-');
        let phys_s = parts
            .next()
            .ok_or_else(|| format!("format HLC tidak valid: {s}"))?;
        let cnt_s = parts
            .next()
            .ok_or_else(|| format!("format HLC tidak valid: {s}"))?;
        let dev = parts
            .next()
            .filter(|d| !d.is_empty())
            .ok_or_else(|| format!("device_id HLC kosong: {s}"))?;
        let physical_ms = phys_s
            .parse::<i64>()
            .map_err(|_| format!("physical_ms HLC tidak valid: {s}"))?;
        let counter = cnt_s
            .parse::<u32>()
            .map_err(|_| format!("counter HLC tidak valid: {s}"))?;
        Ok(Self::new(physical_ms, counter, dev))
    }
}

/// Thread-safe Hybrid Logical Clock resilient to clock skew between peers.
pub struct HlcClock {
    device_id: String,
    state: Mutex<(i64, u32)>,
}

impl HlcClock {
    pub fn new(device_id: impl Into<String>) -> Self {
        Self {
            device_id: device_id.into(),
            state: Mutex::new((0, 0)),
        }
    }

    pub fn with_initial(device_id: impl Into<String>, last: &Hlc) -> Self {
        Self {
            device_id: device_id.into(),
            state: Mutex::new((last.physical_ms, last.counter)),
        }
    }

    pub fn device_id(&self) -> &str {
        &self.device_id
    }

    pub fn tick(&self, now_ms: i64) -> Hlc {
        let now = now_ms.max(0);
        let mut guard = self
            .state
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        let (last_phys, last_cnt) = *guard;
        let next = if now > last_phys {
            (now, 0)
        } else {
            (last_phys, last_cnt.saturating_add(1))
        };
        *guard = next;
        Hlc::new(next.0, next.1, self.device_id.clone())
    }

    pub fn receive(&self, now_ms: i64, remote: &Hlc) -> Hlc {
        let now = now_ms.max(0);
        let mut guard = self
            .state
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        let (last_phys, last_cnt) = *guard;
        let max_phys = now.max(last_phys).max(remote.physical_ms);
        let next_cnt = if max_phys == last_phys && max_phys == remote.physical_ms {
            last_cnt.max(remote.counter).saturating_add(1)
        } else if max_phys == last_phys {
            last_cnt.saturating_add(1)
        } else if max_phys == remote.physical_ms {
            remote.counter.saturating_add(1)
        } else {
            0
        };
        *guard = (max_phys, next_cnt);
        Hlc::new(max_phys, next_cnt, self.device_id.clone())
    }
}
