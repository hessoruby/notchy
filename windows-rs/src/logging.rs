use log::{Level, LevelFilter, Log, Metadata, Record};
use std::fs::{self, File, OpenOptions};
use std::io::Write;
use std::path::PathBuf;
use std::sync::Mutex;

struct FileLogger {
    file: Mutex<Option<File>>,
    level: Level,
}

impl Log for FileLogger {
    fn enabled(&self, meta: &Metadata) -> bool {
        meta.level() <= self.level && meta.target().starts_with("notchy")
    }

    fn log(&self, record: &Record) {
        if !self.enabled(record.metadata()) {
            return;
        }
        let line = format!("{} {:5} {}\n", chrono::Local::now().format("%Y-%m-%d %H:%M:%S"), record.level(), record.args());
        if cfg!(debug_assertions) {
            eprint!("{line}");
        }
        if let Ok(mut guard) = self.file.lock()
            && let Some(f) = guard.as_mut() {
                let _ = f.write_all(line.as_bytes());
            }
    }

    fn flush(&self) {
        if let Ok(mut guard) = self.file.lock()
            && let Some(f) = guard.as_mut() {
                let _ = f.flush();
            }
    }
}

pub fn log_path() -> PathBuf {
    crate::config::cache_dir().parent().map(|p| p.join("notchy.log")).unwrap_or_else(|| PathBuf::from("notchy.log"))
}

pub fn init() {
    let path = log_path();
    if let Some(dir) = path.parent() {
        let _ = fs::create_dir_all(dir);
    }
    if fs::metadata(&path).map(|m| m.len() > 512 * 1024).unwrap_or(false) {
        let _ = fs::remove_file(&path);
    }
    let file = OpenOptions::new().create(true).append(true).open(&path).ok();
    let level = if std::env::var_os("NOTCHY_DEBUG").is_some() { Level::Debug } else { Level::Info };
    let logger = Box::new(FileLogger { file: Mutex::new(file), level });
    if log::set_boxed_logger(logger).is_ok() {
        log::set_max_level(LevelFilter::Debug);
    }
}
