#![cfg_attr(not(windows), allow(dead_code))]

use std::path::PathBuf;
use std::sync::OnceLock;

#[cfg(windows)]
mod win;
#[cfg(windows)]
pub use win::*;

#[cfg(not(windows))]
mod stub;
#[cfg(not(windows))]
pub use stub::*;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct Rect {
    pub x: i32,
    pub y: i32,
    pub w: i32,
    pub h: i32,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Monitor {
    pub name: String,
    pub rect: Rect,
    pub scale: f32,
    pub primary: bool,
}

#[derive(Debug, Clone, PartialEq, Default)]
pub struct MediaState {
    pub title: String,
    pub artist: String,
    pub album: String,
    pub playing: bool,
    pub position: f64,
    pub length: f64,
    pub can_seek: bool,
    pub shuffle: Option<bool>,
}

#[derive(Debug, Clone)]
pub struct Pixels {
    pub width: u32,
    pub height: u32,
    pub rgba: Vec<u8>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct AudioDevice {
    pub id: String,
    pub name: String,
    pub default: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct Stats {
    pub cpu: f32,
    pub memory: f32,
    pub battery: Option<f32>,
    pub charging: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AutostartState {
    Off,
    On,
    BlockedByWindows,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MediaCommand {
    Toggle,
    Next,
    Previous,
    Shuffle(bool),
    Seek(u32),
}

#[derive(Debug)]
pub enum Event {
    Media(Option<MediaState>),
    MediaArt(Option<Pixels>),
    Volume { level: f32, muted: bool },
    Mic { muted: bool },
    AudioDevices(Vec<AudioDevice>),
    Radios { wifi: Option<bool>, bluetooth: Option<bool> },
    Brightness(Option<f32>),
    Fullscreen { monitor: String, active: bool },
    DisplayChanged,
    WallpaperChanged,
    Foreground,
    Command(String),
    SessionEnding,
    Http { tag: String, result: Result<Vec<u8>, String> },
    Image { tag: String, pixels: Option<Pixels> },
}

type Sink = Box<dyn Fn(Event) + Send + Sync>;
static SINK: OnceLock<Sink> = OnceLock::new();

pub fn set_sink(f: impl Fn(Event) + Send + Sync + 'static) {
    let _ = SINK.set(Box::new(f));
}

static SESSION_END: OnceLock<fn()> = OnceLock::new();

pub fn on_session_end(f: fn()) {
    let _ = SESSION_END.set(f);
}

pub fn session_ending() {
    if let Some(f) = SESSION_END.get() {
        f();
    }
}

pub fn emit(event: Event) {
    if let Some(sink) = SINK.get() {
        sink(event);
    }
}

pub fn load_image(path: &std::path::Path, max: u32) -> Option<Pixels> {
    let bytes = std::fs::read(path).ok()?;
    decode_image(&bytes, max)
}

pub fn decode_image(bytes: &[u8], max: u32) -> Option<Pixels> {
    let img = image::load_from_memory(bytes).ok()?;
    let img = if img.width() > max || img.height() > max { img.thumbnail(max, max) } else { img };
    let rgba = img.to_rgba8();
    Some(Pixels { width: rgba.width(), height: rgba.height(), rgba: rgba.into_raw() })
}

pub fn blurred_wallpaper(path: &std::path::Path) -> Option<Pixels> {
    let bytes = std::fs::read(path).ok()?;
    let img = image::load_from_memory(&bytes).ok()?;
    let small = img.thumbnail(480, 270).blur(6.0);
    let rgba = small.to_rgba8();
    Some(Pixels { width: rgba.width(), height: rgba.height(), rgba: rgba.into_raw() })
}

pub fn load_image_async(tag: String, path: PathBuf, max: u32, blur: bool) {
    std::thread::spawn(move || {
        let pixels = if blur { blurred_wallpaper(&path) } else { load_image(&path, max) };
        emit(Event::Image { tag, pixels });
    });
}

pub fn images_in(dir: &std::path::Path) -> Vec<PathBuf> {
    let mut out: Vec<PathBuf> = std::fs::read_dir(dir)
        .into_iter()
        .flatten()
        .flatten()
        .map(|e| e.path())
        .filter(|p| crate::shelf::kind_of(p) == crate::shelf::Kind::Image)
        .collect();
    out.sort();
    out
}
