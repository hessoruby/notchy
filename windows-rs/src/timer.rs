use crate::config::TimerOptions;
use std::time::{Duration, Instant};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Lap {
    Focus,
    Break,
}

#[derive(Debug, Clone)]
pub struct FocusTimer {
    opts: TimerOptions,
    running: bool,
    on_break: bool,
    cycle: i64,
    left: i64,
    lap_end: Option<Instant>,
}

impl FocusTimer {
    pub fn new(opts: TimerOptions) -> FocusTimer {
        let mut t = FocusTimer { opts, running: false, on_break: false, cycle: 0, left: 0, lap_end: None };
        t.left = t.lap_length();
        t
    }

    fn long_break(&self) -> bool {
        self.on_break && self.cycle + 1 >= self.opts.cycles_before_long_break
    }

    pub fn lap_length(&self) -> i64 {
        if !self.on_break {
            self.opts.focus
        } else if self.long_break() {
            self.opts.long_break
        } else {
            self.opts.break_time
        }
    }

    pub fn running(&self) -> bool {
        self.running
    }
    pub fn on_break(&self) -> bool {
        self.on_break
    }
    pub fn seconds_left(&self) -> i64 {
        self.left
    }

    pub fn set_options(&mut self, opts: TimerOptions) {
        self.opts = opts;
        if !self.running && !self.on_break {
            self.left = self.lap_length();
        }
    }

    pub fn toggle(&mut self, now: Instant) {
        self.running = !self.running;
        self.lap_end = if self.running { Some(now + Duration::from_secs(self.left.max(0) as u64)) } else { None };
    }

    pub fn reset(&mut self) {
        self.running = false;
        self.on_break = false;
        self.cycle = 0;
        self.lap_end = None;
        self.left = self.lap_length();
    }

    pub fn tick(&mut self, now: Instant) -> Option<Lap> {
        let end = self.lap_end?;
        let left = end.saturating_duration_since(now).as_secs_f64().round() as i64;
        if left > 0 {
            self.left = left;
            return None;
        }
        let finished = if self.on_break { Lap::Break } else { Lap::Focus };
        if self.on_break {
            self.cycle = (self.cycle + 1) % self.opts.cycles_before_long_break.max(1);
        }
        self.on_break = !self.on_break;
        self.left = self.lap_length();
        self.lap_end = Some(now + Duration::from_secs(self.left.max(0) as u64));
        Some(finished)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn opts() -> TimerOptions {
        TimerOptions { focus: 10, break_time: 3, long_break: 7, cycles_before_long_break: 2 }
    }

    #[test]
    fn runs_focus_then_break_then_long_break() {
        let t0 = Instant::now();
        let mut t = FocusTimer::new(opts());
        assert_eq!(t.seconds_left(), 10);
        t.toggle(t0);
        assert_eq!(t.tick(t0 + Duration::from_secs(4)), None);
        assert_eq!(t.seconds_left(), 6);
        assert_eq!(t.tick(t0 + Duration::from_secs(10)), Some(Lap::Focus));
        assert!(t.on_break());
        assert_eq!(t.seconds_left(), 3, "first break is short");
        assert_eq!(t.tick(t0 + Duration::from_secs(13)), Some(Lap::Break));
        assert!(!t.on_break());
        assert_eq!(t.tick(t0 + Duration::from_secs(23)), Some(Lap::Focus));
        assert_eq!(t.seconds_left(), 7, "second break is long");
    }

    #[test]
    fn pause_keeps_time_and_reset_restores() {
        let t0 = Instant::now();
        let mut t = FocusTimer::new(opts());
        t.toggle(t0);
        t.tick(t0 + Duration::from_secs(3));
        t.toggle(t0 + Duration::from_secs(3));
        assert!(!t.running());
        assert_eq!(t.tick(t0 + Duration::from_secs(100)), None, "paused timer doesn't advance");
        assert_eq!(t.seconds_left(), 7);
        t.reset();
        assert_eq!(t.seconds_left(), 10);
    }

    #[test]
    fn new_options_apply_to_stopped_focus_lap() {
        let mut t = FocusTimer::new(opts());
        t.set_options(TimerOptions { focus: 60, ..opts() });
        assert_eq!(t.seconds_left(), 60);
    }
}
