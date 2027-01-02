// SPDX-License-Identifier: GPL-3.0-or-later
//! `SILVEX_LIVE=<file>`: settings that change while the title runs, read from a small text file ten times a second.
//!
//! The launcher writes the file (whole, by a rename) and decides; this only applies. One `name=value` a line:
//! `draw`, `traffic`, `crowd` (parts of 1, as `SVX_DRAW_SCALE` and the densities), `rate` (frames a second,
//! 10 to 240, from the first drawn world on), `set` (as `SVX_TITLE_SET`) and `hold` (`1` while the launcher
//! suspends the game: the title's clock stands still, `modules::held_clock`). A name left out, or a value out
//! of range, is as the title was started, so an empty or missing file undoes everything. The bridge reads
//! `made` and `note` from the same file (tools/metal/bridge/silvex-live.h). Nothing of the title's files or
//! code is changed: these are the values the switches above already hold in memory.

use std::time::Duration;

#[derive(Debug, Clone, Default, PartialEq)]
pub struct Asked {
    pub draw: Option<f32>,
    pub traffic: Option<f32>,
    pub crowd: Option<f32>,
    pub rate: Option<u32>,
    pub set: String,
    pub hold: bool,
}

pub fn parse(text: &str) -> Asked {
    let mut a = Asked::default();
    let part = |v: &str, min: f32| v.parse::<f32>().ok().filter(|v| v.is_finite() && (min..=1.5).contains(v));
    for line in text.lines() {
        let Some((name, value)) = line.split_once('=') else { continue };
        let value = value.trim();
        match name.trim() {
            "draw" => a.draw = part(value, 0.2),
            "traffic" => a.traffic = part(value, 0.0),
            "crowd" => a.crowd = part(value, 0.0),
            "rate" => a.rate = value.parse().ok().filter(|r| (10..=240).contains(r)),
            "set" => a.set = value.to_owned(),
            "hold" => a.hold = value == "1",
            _ => {}
        }
    }
    a
}

/// Whether a run is steered by a file: the detail hold then runs whatever the switch says.
pub fn on() -> bool {
    std::env::var("SILVEX_LIVE").is_ok_and(|v| !v.trim().is_empty())
}

fn apply(a: &Asked, was: &Asked) {
    // First: a launcher that asked for a hold waits for it before it stops us.
    if a.hold != was.hold {
        crate::modules::held_clock::ask(a.hold);
    }
    crate::population::live(a.draw, a.traffic, a.crowd);
    if a.rate != was.rate {
        crate::settings::live_rate(a.rate);
    }
    if a.set != was.set {
        crate::title_fields::live(&a.set);
        crate::settings::title_again();
    }
    tracing::info!(asked = ?a, "SILVEX_LIVE");
}

/// Starts the thread that looks. Call after the switches were read and the hooks placed.
pub fn start() {
    // Read in the program's file by a launcher, to know what this build can do.
    tracing::info!("can: SILVEX_HOLD_WINDOW");
    if !on() {
        return;
    }
    let Ok(path) = std::env::var("SILVEX_LIVE") else { return };
    // The host's path, on the drive Wine keeps for the host's root.
    let path = if path.starts_with('/') && cfg!(windows) { format!("Z:{path}") } else { path };
    let spawned = std::thread::Builder::new().name("silvex-live".into()).spawn(move || {
        let mut was = Asked::default();
        loop {
            let now = parse(&std::fs::read_to_string(&path).unwrap_or_default());
            if now != was {
                apply(&now, &was);
                was = now;
            }
            // Short, so that a hold begins and ends within a tenth of a second of being asked for.
            std::thread::sleep(Duration::from_millis(100));
        }
    });
    if let Err(e) = spawned {
        tracing::warn!("SILVEX_LIVE: its thread did not start ({e}): nothing changes during play");
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_file_is_read_line_by_line_and_bad_values_are_left_out() {
        let a = parse("draw=0.35\ntraffic = 0.1\r\ncrowd=9\nrate=12\nmade=4\nnote=Warm\nset=lod_scale=0.5,vrs_enabled=1\nrubbish\n");
        assert_eq!((a.draw, a.traffic, a.crowd, a.rate), (Some(0.35), Some(0.1), None, Some(12)));
        assert_eq!(a.set, "lod_scale=0.5,vrs_enabled=1");
        assert_eq!(parse("draw=0.1\nrate=5\ntraffic=NaN"), Asked::default());
        assert_eq!(parse(""), Asked::default());
        assert!(parse("draw=0.35\nhold=1\n").hold);
        assert!(!parse("hold=yes").hold && !parse("hold=0").hold);
    }
}
