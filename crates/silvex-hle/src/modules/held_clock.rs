// SPDX-License-Identifier: GPL-3.0-or-later
//! `hold=1` in the `SILVEX_LIVE` file: the title's clock stands still, for a launcher that suspends the game.
//!
//! A launcher that stops every process of a game (SIGSTOP) and lets them run again later (SIGCONT) keeps the
//! frame and the state, but not the time: the host's counter went on, so the title's first frame afterwards
//! measures the whole stop as one frame. The title cuts seven of its nine timers to 1/15 s (`silvex-loader`,
//! `time_step.rs`), two it does not, and its hang check reads the same counter.
//!
//! With the module bound, the title's two running clocks (`QueryPerformanceCounter` and `GetTickCount64`,
//! which are all it imports besides the calendar) are the host's less what was held. The order a launcher keeps:
//!
//! 1. it writes `hold=1`; within a tenth of a second the clock stands (`SILVEX_HOLD clock stands`), the bridge takes
//!    the window and the Dock icon away and shows no more frames (tools/metal/bridge/silvex-live.h), and its line
//!    `SILVEX_HOLD on` tells the launcher that all of it is done;
//! 2. it stops the processes. Between the two the title still runs, at a time that does not move;
//! 3. later it lets them run and writes the file without `hold`; the clock goes on from where it stood, and
//!    `SILVEX_HOLD clock runs held_ms=<n>` is logged, and the bridge's `SILVEX_HOLD off held_ms=<n>`.
//!
//! So neither the stop nor the wait on either side of it is ever seen by the title. The calendar
//! (`GetSystemTimeAsFileTime`, `GetSystemTimePreciseAsFileTime`) stays the host's: a save made after a week
//! away should carry today's date. Sleeps and waits with a time limit are the host's too; a stopped thread
//! finds its limit passed when it runs again, as after any long stall. Our own code (frame pacing, audio,
//! the graphics queue) reads the host's clocks and is not held.
//!
//! `SVX_HOLD=0` leaves the two imports with the host, and `hold` then does nothing.
#![allow(non_snake_case)]

use std::sync::RwLock;

/// The switch that leaves the module out.
pub(crate) const SWITCH: &str = "SVX_HOLD";

/// Whether the title's clocks go through here: only with a launcher that can ask.
pub(crate) fn on() -> bool {
    crate::live_file::on() && std::env::var_os(SWITCH).is_none_or(|v| v != "0")
}

/// The title's time, in ticks of the host's counter.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub(crate) struct Clock {
    /// The host's counter when the hold began. `None` while time runs.
    held_at: Option<i64>,
    /// Ticks held so far, in holds that are over.
    behind: i64,
}

impl Clock {
    /// What the title reads when the host's counter says `host`.
    pub(crate) fn read(&self, host: i64) -> i64 {
        self.held_at.unwrap_or(host).saturating_sub(self.behind)
    }
    /// Time stands from `host` on. A second ask changes nothing.
    pub(crate) fn hold(&mut self, host: i64) -> bool {
        if self.held_at.is_some() {
            return false;
        }
        self.held_at = Some(host);
        true
    }
    /// Time goes on at `host`, and the ticks the hold took. `None` when nothing was held.
    pub(crate) fn release(&mut self, host: i64) -> Option<i64> {
        let from = self.held_at.take()?;
        // A counter that went back would make the title's time jump ahead.
        let held = host.saturating_sub(from).max(0);
        self.behind = self.behind.saturating_add(held);
        Some(held)
    }
}

/// Read at every call of the title's clock, written twice in a suspension.
static CLOCK: RwLock<Clock> = RwLock::new(Clock { held_at: None, behind: 0 });

fn read(host: i64) -> i64 {
    CLOCK.read().unwrap_or_else(|e| e.into_inner()).read(host)
}

#[cfg(windows)]
#[link(name = "kernel32")]
unsafe extern "system" {
    #[link_name = "QueryPerformanceCounter"]
    fn host_counter(count: *mut i64) -> i32;
    #[link_name = "QueryPerformanceFrequency"]
    fn host_frequency(frequency: *mut i64) -> i32;
}

#[cfg(windows)]
fn host_now() -> i64 {
    let mut now = 0;
    // SAFETY: writes one integer we own.
    unsafe { host_counter(&mut now) };
    now
}

#[cfg(windows)]
fn frequency() -> i64 {
    static FREQUENCY: std::sync::OnceLock<i64> = std::sync::OnceLock::new();
    *FREQUENCY.get_or_init(|| {
        let mut f = 0;
        // SAFETY: as above.
        unsafe { host_frequency(&mut f) };
        f.max(1)
    })
}

/// Ticks of a counter with `frequency` ticks a second, as milliseconds.
pub(crate) fn milliseconds(ticks: i64, frequency: i64) -> u64 {
    (i128::from(ticks.max(0)) * 1000 / i128::from(frequency.max(1))) as u64
}

/// What the launcher asked for in the live file. Does nothing without the module.
#[cfg(windows)]
pub(crate) fn ask(hold: bool) {
    if !on() {
        if hold {
            tracing::warn!("SILVEX_HOLD refused: {SWITCH}=0 left the title's clocks with the host");
        }
        return;
    }
    let now = host_now();
    let mut clock = CLOCK.write().unwrap_or_else(|e| e.into_inner());
    if hold {
        if clock.hold(now) {
            drop(clock);
            tracing::info!("SILVEX_HOLD clock stands");
        }
    } else if let Some(held) = clock.release(now) {
        drop(clock);
        tracing::info!("SILVEX_HOLD clock runs held_ms={}", milliseconds(held, frequency()));
    }
}

#[cfg(not(windows))]
pub(crate) fn ask(_: bool) {}

#[cfg(windows)]
extern "system" fn QueryPerformanceCounter(count: *mut i64) -> i32 {
    if count.is_null() {
        return 0;
    }
    // SAFETY: the title's own place for the answer, checked above.
    unsafe { *count = read(host_now()) };
    1
}

/// The host's is milliseconds since the system started and its counter starts there too (Wine reads one
/// monotonic clock for both), so the held counter gives the held tick count.
#[cfg(windows)]
extern "system" fn GetTickCount64() -> u64 {
    milliseconds(read(host_now()), frequency())
}

#[cfg(windows)]
pub(crate) fn module() -> crate::HleModule {
    use crate::hle_export;
    tracing::info!("SILVEX_HOLD ready");
    crate::HleModule {
        name: "held_clock",
        dlls: &["kernel32.dll", "kernelbase.dll", "api-ms-win-core-profile-*", "api-ms-win-core-sysinfo-*"],
        exports: vec![hle_export!(QueryPerformanceCounter), hle_export!(GetTickCount64)],
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_hold_is_never_seen_by_the_title() {
        let mut c = Clock::default();
        assert_eq!(c.read(1_000), 1_000);
        assert!(c.hold(1_500));
        // Still running before the stop, and again after it: the same instant.
        assert_eq!(c.read(1_600), 1_500);
        assert_eq!(c.read(9_000_000), 1_500);
        assert_eq!(c.release(9_000_100), Some(8_998_600));
        assert_eq!(c.read(9_000_100), 1_500);
        assert_eq!(c.read(9_000_350), 1_750);
    }

    #[test]
    fn holds_add_up_and_a_second_ask_changes_nothing() {
        let mut c = Clock::default();
        assert_eq!(c.release(50), None);
        assert!(c.hold(100));
        assert!(!c.hold(400));
        assert_eq!(c.release(600), Some(500));
        assert!(c.hold(1_000));
        assert_eq!(c.release(1_250), Some(250));
        assert_eq!(c.read(2_000), 1_250);
        // A counter that went back takes nothing away.
        assert!(c.hold(3_000));
        assert_eq!(c.release(2_000), Some(0));
        assert_eq!(c.read(3_000), 2_250);
    }

    #[test]
    fn the_title_never_reads_an_earlier_time_than_before() {
        let mut c = Clock::default();
        let mut last = i64::MIN;
        let mut check = |c: &Clock, host| {
            let now = c.read(host);
            assert!(now >= last, "{now} after {last}");
            last = now;
        };
        check(&c, 10);
        c.hold(20);
        check(&c, 30);
        c.release(5_000);
        check(&c, 5_000);
        check(&c, 5_001);
        c.hold(6_000);
        check(&c, 7_000);
        c.release(8_000);
        check(&c, 8_000);
    }

    #[test]
    fn ticks_become_milliseconds() {
        assert_eq!(milliseconds(10_000_000, 10_000_000), 1_000);
        assert_eq!(milliseconds(-5, 10_000_000), 0);
        assert_eq!(milliseconds(25, 0), 25_000);
    }
}
