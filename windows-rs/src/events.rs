use crate::config::write_atomic;
use chrono::{Datelike, Duration, Local, NaiveDate, NaiveDateTime, NaiveTime, Weekday};
use serde::{Deserialize, Serialize};
use std::fs;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Event {
    pub id: String,
    pub title: String,
    pub start: NaiveDateTime,
    #[serde(default = "no_reminder")]
    pub reminder_minutes: i64,
    #[serde(default)]
    pub reminded: bool,
}

fn no_reminder() -> i64 {
    -1
}

pub struct Calendar {
    path: PathBuf,
    pub events: Vec<Event>,
    next_id: u64,
}

#[derive(Debug, Clone, PartialEq)]
pub struct DayCell {
    pub date: NaiveDate,
    pub in_month: bool,
    pub today: bool,
    pub has_events: bool,
}

pub fn parse_time(text: &str) -> Option<NaiveTime> {
    let t = text.trim();
    NaiveTime::parse_from_str(t, "%H:%M").or_else(|_| NaiveTime::parse_from_str(t, "%H%M")).ok()
}

pub fn month_grid(year: i32, month: u32, week_start: Weekday, today: NaiveDate, events: &[Event]) -> Vec<DayCell> {
    let first = NaiveDate::from_ymd_opt(year, month, 1).unwrap_or(today);
    let lead = (first.weekday().num_days_from_monday() + 7 - week_start.num_days_from_monday()) % 7;
    let start = first - Duration::days(lead as i64);
    (0..42)
        .map(|i| {
            let date = start + Duration::days(i);
            DayCell {
                date,
                in_month: date.month() == first.month(),
                today: date == today,
                has_events: events.iter().any(|e| e.start.date() == date),
            }
        })
        .collect()
}

pub fn shift_month(year: i32, month: u32, offset: i32) -> (i32, u32) {
    let index = year * 12 + month as i32 - 1 + offset;
    (index.div_euclid(12), index.rem_euclid(12) as u32 + 1)
}

impl Calendar {
    pub fn open(dir: &Path) -> Calendar {
        let path = dir.join("events.json");
        let mut events: Vec<Event> = fs::read_to_string(&path)
            .ok()
            .and_then(|t| serde_json::from_str::<Vec<serde_json::Value>>(&t).ok())
            .unwrap_or_default()
            .into_iter()
            .filter_map(|v| serde_json::from_value::<Event>(v).ok())
            .filter(|e| !e.title.trim().is_empty())
            .collect();
        events.sort_by_key(|e| e.start);
        Calendar { path, events, next_id: 1 }
    }

    fn save(&self) {
        let text = serde_json::to_string_pretty(&self.events).unwrap_or_else(|_| "[]".into());
        if let Err(err) = write_atomic(&self.path, text.as_bytes()) {
            log::warn!("calendar: can't save {} ({err})", self.path.display());
        }
    }

    pub fn on(&self, date: NaiveDate) -> Vec<&Event> {
        self.events.iter().filter(|e| e.start.date() == date).collect()
    }

    pub fn add(&mut self, date: NaiveDate, title: &str, time: &str, reminder_minutes: i64) -> Result<(), String> {
        let title = title.trim();
        if title.is_empty() {
            return Err("Give the event a title.".into());
        }
        let time = parse_time(time).ok_or("Use a 24-hour time like 09:30.")?;
        let id = format!("{}-{}", Local::now().timestamp(), self.next_id);
        self.next_id += 1;
        self.events.push(Event {
            id,
            title: title.chars().take(200).collect(),
            start: date.and_time(time),
            reminder_minutes: reminder_minutes.clamp(-1, 24 * 60),
            reminded: false,
        });
        self.events.sort_by_key(|e| e.start);
        self.save();
        Ok(())
    }

    pub fn remove(&mut self, id: &str) {
        let before = self.events.len();
        self.events.retain(|e| e.id != id);
        if self.events.len() != before {
            self.save();
        }
    }

    pub fn due(&mut self, now: NaiveDateTime) -> Vec<Event> {
        let mut fired = Vec::new();
        let mut changed = false;
        for e in self.events.iter_mut() {
            if e.reminded || e.reminder_minutes < 0 {
                continue;
            }
            let at = e.start - Duration::minutes(e.reminder_minutes);
            if now >= at {
                e.reminded = true;
                changed = true;
                if now <= at + Duration::hours(1) {
                    fired.push(e.clone());
                }
            }
        }
        if changed {
            self.save();
        }
        fired
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn d(y: i32, m: u32, day: u32) -> NaiveDate {
        NaiveDate::from_ymd_opt(y, m, day).unwrap()
    }

    #[test]
    fn grid_starts_on_week_start_and_marks_today() {
        let g = month_grid(2026, 11, Weekday::Mon, d(2026, 11, 29), &[]);
        assert_eq!(g.len(), 42);
        assert_eq!(g[0].date, d(2026, 10, 26));
        assert!(!g[0].in_month);
        assert_eq!(g[6].date, d(2026, 11, 1));
        assert!(g.iter().find(|c| c.date == d(2026, 11, 29)).unwrap().today);
        let g = month_grid(2026, 11, Weekday::Sun, d(2026, 11, 29), &[]);
        assert_eq!(g[0].date, d(2026, 11, 1));
    }

    #[test]
    fn shift_month_wraps_years() {
        assert_eq!(shift_month(2026, 12, 1), (2027, 1));
        assert_eq!(shift_month(2026, 1, -1), (2025, 12));
        assert_eq!(shift_month(2026, 5, -17), (2024, 12));
    }

    #[test]
    fn parse_time_accepts_24h() {
        assert_eq!(parse_time("09:30"), NaiveTime::from_hms_opt(9, 30, 0));
        assert_eq!(parse_time("9:05"), NaiveTime::from_hms_opt(9, 5, 0));
        assert_eq!(parse_time("2359"), NaiveTime::from_hms_opt(23, 59, 0));
        assert_eq!(parse_time("25:00"), None);
        assert_eq!(parse_time("noon"), None);
    }

    #[test]
    fn add_remove_and_reminders() {
        let dir = std::env::temp_dir().join(format!("notchy-cal-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        let mut cal = Calendar::open(&dir);
        assert!(cal.add(d(2026, 11, 30), "", "09:00", 5).is_err());
        assert!(cal.add(d(2026, 11, 30), "Standup", "9am", 5).is_err());
        cal.add(d(2026, 11, 30), "Standup", "09:30", 5).unwrap();
        cal.add(d(2026, 11, 30), "Old", "08:00", 0).unwrap();
        let start = d(2026, 11, 30).and_hms_opt(9, 25, 0).unwrap();
        let due = cal.due(start);
        assert_eq!(due.len(), 1, "the 08:00 reminder is over an hour late and is skipped");
        assert_eq!(due[0].title, "Standup");
        assert!(cal.due(start).is_empty(), "fires once");
        let reopened = Calendar::open(&dir);
        assert_eq!(reopened.on(d(2026, 11, 30)).len(), 2);
        assert!(reopened.events.iter().all(|e| e.reminded));
        let id = reopened.events[0].id.clone();
        let mut cal = reopened;
        cal.remove(&id);
        assert_eq!(cal.events.len(), 1);
        let _ = fs::remove_dir_all(&dir);
    }
}
