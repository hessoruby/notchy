use super::{AutostartState, MediaCommand, Monitor, Rect, Stats};
use std::path::{Path, PathBuf};

pub fn init() {}
pub fn shutdown() {}

pub fn monitors() -> Vec<Monitor> {
    vec![Monitor { name: "DEV".into(), rect: Rect { x: 0, y: 0, w: 1920, h: 1080 }, scale: 1.0, primary: true }]
}

pub fn setup_island_window(_hwnd: isize) {}
pub fn set_input_region(_hwnd: isize, _rects: &[(Rect, i32)]) {}
pub fn keep_on_top(_hwnd: isize) {}
pub fn activate_window(_hwnd: isize) {}
pub fn reserve_top(monitor: &Monitor, _height: i32, _reserve: bool) -> i32 {
    monitor.rect.y
}
pub fn release_appbars_except(_names: &[String]) {}
pub fn release_all_appbars() {}

pub fn claim_single_instance() -> bool {
    true
}
pub fn send_to_running(_cmd: &str) -> bool {
    false
}

pub fn start_media() {}
pub fn media_command(_cmd: MediaCommand) {}
pub fn start_audio() {}
pub fn set_volume(_level: f32) {}
pub fn set_muted(_muted: bool) {}
pub fn set_mic_muted(_muted: bool) {}
pub fn set_default_device(_id: &str) {}
pub fn start_radios() {}
pub fn set_radio(_wifi: bool, _on: bool) {}
pub fn start_brightness() {}
pub fn set_brightness(_level: f32) {}
pub fn refresh_brightness() {}

pub fn stats() -> Stats {
    Stats { cpu: 0.12, memory: 0.4, battery: Some(0.8), charging: false }
}

pub fn autostart() -> AutostartState {
    AutostartState::Off
}
pub fn set_autostart(_on: bool) {}
#[allow(dead_code)]
pub fn set_autostart_with(_on: bool, _override_block: bool) {}

pub fn open(target: &str) {
    let _ = std::process::Command::new("xdg-open").arg(target).spawn();
}
pub fn open_path(path: &Path) {
    let _ = std::process::Command::new("xdg-open").arg(path).spawn();
}
pub fn run_command(command: &str) {
    let _ = std::process::Command::new("sh").arg("-c").arg(command).spawn();
}
pub fn pick_image(_owner: isize) -> Option<PathBuf> {
    None
}
pub fn pick_folder(_owner: isize) -> Option<PathBuf> {
    None
}
pub fn drag_out(_path: &Path) {}
pub fn http_get(tag: String, _url: String) {
    super::emit(super::Event::Http { tag, result: Err("offline in the dev build".into()) });
}
pub fn wallpaper_path() -> Option<PathBuf> {
    None
}
pub fn week_start() -> chrono::Weekday {
    chrono::Weekday::Mon
}
pub fn icon_font() -> &'static str {
    "Segoe Fluent Icons"
}
pub fn text_font() -> &'static str {
    ""
}
