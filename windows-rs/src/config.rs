use serde::Deserialize;
use serde_json::{json, Map, Value};
use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::time::SystemTime;

pub const NOOK_CARDS: &[&str] = &["media", "controls", "photo", "stats", "launcher"];
pub const TABS: &[&str] = &["nook", "music", "calendar", "tray", "notes", "timer", "settings"];
pub const MAX_LINKS: usize = 8;

pub fn config_dir() -> PathBuf {
    if let Some(dir) = std::env::var_os("NOTCHY_CONFIG_DIR") {
        return PathBuf::from(dir);
    }
    if cfg!(windows) {
        let base = std::env::var_os("APPDATA").map(PathBuf::from).unwrap_or_else(|| home().join("AppData").join("Roaming"));
        return base.join("notchy");
    }
    let base = std::env::var_os("XDG_CONFIG_HOME").map(PathBuf::from).unwrap_or_else(|| home().join(".config"));
    base.join("notchy")
}

pub fn data_dir() -> PathBuf {
    if let Some(dir) = std::env::var_os("NOTCHY_DATA_DIR") {
        return PathBuf::from(dir);
    }
    config_dir().join("data")
}

pub fn cache_dir() -> PathBuf {
    if cfg!(windows)
        && let Some(local) = std::env::var_os("LOCALAPPDATA") {
            return PathBuf::from(local).join("notchy").join("cache");
        }
    config_dir().join("cache")
}

fn home() -> PathBuf {
    std::env::var_os("USERPROFILE")
        .or_else(|| std::env::var_os("HOME"))
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("."))
}

fn default_links() -> Value {
    json!([
        {"name": "Files", "icon": "folder", "command": "explorer \"%USERPROFILE%\""},
        {"name": "Downloads", "icon": "download", "command": "explorer \"%USERPROFILE%\\Downloads\""},
        {"name": "Terminal", "icon": "terminal", "command": "wt"},
        {"name": "Web", "icon": "public", "url": "https://duckduckgo.com"},
        {"name": "Settings", "icon": "settings", "url": "ms-settings:"},
        {"name": "Calculator", "icon": "calculate", "command": "calc"}
    ])
}

pub fn defaults() -> Value {
    json!({
        "position": {"anchor": "center", "offsetY": 6, "marginX": 16, "screens": [], "tucked": false},
        "appearance": {
            "pillHeight": 34,
            "idleWidth": 196,
            "pillRadius": 17,
            "expandedRadius": 28,
            "background": "#000000",
            "activityLine": false,
            "glass": true,
            "wallpaperPath": "",
            "fontFamily": "",
            "iconFont": "Material Symbols Rounded",
            "accent": "#0a84ff"
        },
        "behavior": {
            "openOnHover": true,
            "hoverOpenDelay": 160,
            "closeDelay": 380,
            "hideInFullscreen": true,
            "gestures": true
        },
        "tabs": ["nook", "music", "calendar", "tray", "notes", "timer", "settings"],
        "notifications": {"enabled": false, "timeout": 6000, "width": 420, "showOverFullscreen": false},
        "activities": {
            "volume": true,
            "brightness": true,
            "bluetooth": true,
            "charging": true,
            "downloads": true,
            "jobs": true,
            "recording": true,
            "privacyDots": true,
            "calendar": true,
            "network": true,
            "battery": true,
            "media": true
        },
        "battery": {"low": 20, "critical": 10},
        "network": {"ignoreInterfaces": ["tailscale", "zt"]},
        "media": {"filterDuplicatePlayers": true, "lyricsInPill": false},
        "timer": {"focus": 1500, "breakTime": 300, "longBreak": 900, "cyclesBeforeLongBreak": 4},
        "phone": {"enabled": true},
        "links": default_links(),
        "photo": {"source": "local", "path": "", "slideshowSeconds": 0, "github": ""},
        "windows": {
            "startWithWindows": true,
            "reserveSpace": true,
            "nookCards": ["media", "controls", "photo", "stats", "launcher"]
        }
    })
}

const INT_RANGES: &[(&str, &str, i64, i64)] = &[
    ("position", "offsetY", 0, 400),
    ("position", "marginX", 0, 2000),
    ("appearance", "pillHeight", 24, 56),
    ("appearance", "idleWidth", 60, 800),
    ("appearance", "expandedRadius", 0, 64),
    ("appearance", "pillRadius", 0, 28),
    ("behavior", "hoverOpenDelay", 0, 5000),
    ("behavior", "closeDelay", 0, 10000),
    ("battery", "low", 1, 100),
    ("battery", "critical", 1, 100),
    ("timer", "focus", 60, 6 * 3600),
    ("timer", "breakTime", 60, 3 * 3600),
    ("timer", "longBreak", 60, 3 * 3600),
    ("timer", "cyclesBeforeLongBreak", 1, 24),
    ("photo", "slideshowSeconds", 0, 3600),
];

pub fn merge(defaults: &Value, value: &Value) -> Value {
    match (defaults, value) {
        (Value::Object(d), Value::Object(v)) => {
            let mut out = Map::new();
            for (k, val) in v {
                if !d.contains_key(k) {
                    out.insert(k.clone(), val.clone());
                }
            }
            for (k, dv) in d {
                let merged = match v.get(k) {
                    Some(val) => merge(dv, val),
                    None => dv.clone(),
                };
                out.insert(k.clone(), merged);
            }
            Value::Object(out)
        }
        (Value::Object(_), _) => defaults.clone(),
        (Value::Bool(_), Value::Bool(_)) => value.clone(),
        (Value::Number(_), Value::Number(_)) => value.clone(),
        (Value::String(_), Value::String(_)) => value.clone(),
        (Value::Array(_), Value::Array(_)) => value.clone(),
        _ => defaults.clone(),
    }
}

fn is_valid_link(link: &Value) -> bool {
    link.as_object().is_some_and(|o| {
        o.get("url").is_some_and(Value::is_string) || o.get("command").is_some_and(Value::is_string)
    })
}

fn known_list(list: Option<&Value>, known: &[&str]) -> Vec<Value> {
    let mut out: Vec<Value> = Vec::new();
    for item in list.and_then(Value::as_array).into_iter().flatten() {
        if let Some(s) = item.as_str()
            && known.contains(&s) && !out.iter().any(|v| v.as_str() == Some(s)) {
                out.push(Value::String(s.to_owned()));
            }
    }
    out
}

pub fn valid_github_user(name: &str) -> bool {
    !name.is_empty()
        && name.len() <= 39
        && !name.starts_with('-')
        && !name.ends_with('-')
        && !name.contains("--")
        && name.chars().all(|c| c.is_ascii_alphanumeric() || c == '-')
}

pub fn valid_hex_color(s: &str) -> bool {
    s.strip_prefix('#').is_some_and(|h| matches!(h.len(), 3 | 6 | 8) && h.bytes().all(|b| b.is_ascii_hexdigit()))
}

pub fn clamp(options: &mut Value) {
    for key in ["accent", "background"] {
        if !options["appearance"][key].as_str().is_some_and(valid_hex_color) {
            options["appearance"][key] = defaults()["appearance"][key].clone();
        }
    }
    for (section, key, lo, hi) in INT_RANGES {
        let slot = &mut options[*section][*key];
        let n = slot.as_f64().unwrap_or(*lo as f64);
        *slot = json!((n.round() as i64).clamp(*lo, *hi));
    }
    let anchor = options["position"]["anchor"].as_str().unwrap_or("center");
    if !matches!(anchor, "left" | "center" | "right") {
        options["position"]["anchor"] = json!("center");
    }
    let links: Vec<Value> = options["links"]
        .as_array()
        .map(|a| a.iter().filter(|l| is_valid_link(l)).take(MAX_LINKS).cloned().collect())
        .unwrap_or_default();
    options["links"] = Value::Array(links);

    let tabs: Vec<Value> = options["tabs"].as_array().map(|a| a.iter().filter(|t| t.is_string()).cloned().collect()).unwrap_or_default();
    options["tabs"] = Value::Array(tabs);

    let cards = known_list(options["windows"].get("nookCards"), NOOK_CARDS);
    options["windows"]["nookCards"] = if cards.is_empty() { defaults()["windows"]["nookCards"].clone() } else { Value::Array(cards) };

    let source = options["photo"]["source"].as_str().unwrap_or("local");
    if !matches!(source, "local" | "github") {
        options["photo"]["source"] = json!("local");
    }
    let user = options["photo"]["github"].as_str().unwrap_or("").trim().to_owned();
    options["photo"]["github"] = json!(if valid_github_user(&user) { user } else { String::new() });
}

pub fn migrate(raw: &mut Value) {
    if let Some(win) = raw.get_mut("windows").and_then(Value::as_object_mut)
        && !win.contains_key("reserveSpace") {
            win.insert("startWithWindows".into(), json!(true));
        }
}

pub fn normalize(raw: &Value) -> Value {
    let mut merged = merge(&defaults(), raw);
    clamp(&mut merged);
    merged
}

#[derive(Debug, Clone, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Options {
    pub position: Position,
    pub appearance: Appearance,
    pub behavior: Behavior,
    pub tabs: Vec<String>,
    pub activities: Activities,
    pub battery: Battery,
    pub timer: TimerOptions,
    pub links: Vec<Link>,
    pub photo: Photo,
    pub windows: WindowsOptions,
}

#[derive(Debug, Clone, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Position {
    pub anchor: String,
    pub offset_y: i64,
    pub margin_x: i64,
    pub screens: Vec<Value>,
    pub tucked: bool,
}

#[derive(Debug, Clone, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Appearance {
    pub pill_height: i64,
    pub idle_width: i64,
    pub pill_radius: i64,
    pub expanded_radius: i64,
    pub background: String,
    pub activity_line: bool,
    pub glass: bool,
    pub wallpaper_path: String,
    pub font_family: String,
    pub accent: String,
}

#[derive(Debug, Clone, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Behavior {
    pub open_on_hover: bool,
    pub hover_open_delay: i64,
    pub close_delay: i64,
    pub hide_in_fullscreen: bool,
    pub gestures: bool,
}

#[derive(Debug, Clone, Deserialize, PartialEq)]
pub struct Activities {
    pub volume: bool,
    pub brightness: bool,
    pub charging: bool,
    pub battery: bool,
    pub media: bool,
    pub calendar: bool,
}

#[derive(Debug, Clone, Deserialize, PartialEq)]
pub struct Battery {
    pub low: i64,
    pub critical: i64,
}

#[derive(Debug, Clone, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct TimerOptions {
    pub focus: i64,
    pub break_time: i64,
    pub long_break: i64,
    pub cycles_before_long_break: i64,
}

#[derive(Debug, Clone, Deserialize, PartialEq, Default)]
pub struct Link {
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub icon: String,
    #[serde(default)]
    pub url: Option<String>,
    #[serde(default)]
    pub command: Option<String>,
}

#[derive(Debug, Clone, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Photo {
    pub source: String,
    pub path: String,
    pub slideshow_seconds: i64,
    pub github: String,
}

#[derive(Debug, Clone, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct WindowsOptions {
    pub start_with_windows: bool,
    pub reserve_space: bool,
    pub nook_cards: Vec<String>,
}

impl Options {
    pub fn from_value(v: &Value) -> Options {
        serde_json::from_value(v.clone()).unwrap_or_else(|err| {
            log::error!("config: typed view failed ({err}); using defaults");
            serde_json::from_value(normalize(&Value::Null)).expect("defaults deserialize")
        })
    }

    pub fn shown_tabs(&self) -> Vec<String> {
        let mut out: Vec<String> = Vec::new();
        for t in &self.tabs {
            if TABS.contains(&t.as_str()) && !out.contains(t) {
                out.push(t.clone());
            }
        }
        if out.is_empty() {
            out = TABS.iter().map(|s| s.to_string()).collect();
        }
        out
    }
}

pub fn set_path(options: &mut Value, path: &str, value: Value) -> bool {
    let mut keys: Vec<&str> = path.split('.').collect();
    let Some(last) = keys.pop() else { return false };
    let mut node = options;
    for key in keys {
        match node.get_mut(key) {
            Some(next) if next.is_object() => node = next,
            _ => return false,
        }
    }
    match node.as_object_mut() {
        Some(obj) => {
            obj.insert(last.to_owned(), value);
            true
        }
        None => false,
    }
}

pub fn toggle_tab(options: &Value, tab: &str) -> Option<Value> {
    let opts = Options::from_value(options);
    let mut shown = opts.shown_tabs();
    if let Some(i) = shown.iter().position(|t| t == tab) {
        if shown.len() == 1 {
            return None;
        }
        shown.remove(i);
    } else if TABS.contains(&tab) {
        shown.push(tab.to_owned());
    } else {
        return None;
    }
    Some(with_tabs(&opts, shown))
}

pub fn move_tab(options: &Value, tab: &str, delta: i64) -> Option<Value> {
    let opts = Options::from_value(options);
    let mut shown = opts.shown_tabs();
    let i = shown.iter().position(|t| t == tab)? as i64;
    let j = i + delta;
    if j < 0 || j >= shown.len() as i64 {
        return None;
    }
    let item = shown.remove(i as usize);
    shown.insert(j as usize, item);
    Some(with_tabs(&opts, shown))
}

fn with_tabs(opts: &Options, shown: Vec<String>) -> Value {
    let others = opts.tabs.iter().filter(|t| !TABS.contains(&t.as_str())).cloned();
    Value::Array(shown.into_iter().chain(others).map(Value::String).collect())
}

pub struct ConfigFile {
    path: PathBuf,
    pub value: Value,
    last_written: String,
    last_mtime: Option<SystemTime>,
}

impl ConfigFile {
    pub fn open(dir: &Path) -> ConfigFile {
        let mut file = ConfigFile {
            path: dir.join("config.json"),
            value: normalize(&Value::Null),
            last_written: String::new(),
            last_mtime: None,
        };
        file.reload();
        file
    }

    pub fn path(&self) -> &Path {
        &self.path
    }

    pub fn options(&self) -> Options {
        Options::from_value(&self.value)
    }

    pub fn reload(&mut self) -> bool {
        self.last_mtime = mtime(&self.path);
        let raw = match fs::read_to_string(&self.path) {
            Ok(text) if text == self.last_written => return false,
            Ok(text) => match serde_json::from_str::<Value>(&text) {
                Ok(v) => v,
                Err(err) => {
                    log::warn!("config: ignoring {} ({err})", self.path.display());
                    return false;
                }
            },
            Err(err) if err.kind() == io::ErrorKind::NotFound => Value::Null,
            Err(err) => {
                log::warn!("config: can't read {} ({err})", self.path.display());
                return false;
            }
        };
        let mut raw = raw;
        let original = raw.clone();
        migrate(&mut raw);
        let merged = normalize(&raw);
        let changed = merged != self.value;
        self.value = merged;
        if self.value != original
            && let Err(err) = self.write() {
                log::warn!("config: can't save {} ({err})", self.path.display());
            }
        changed
    }

    pub fn changed_on_disk(&self) -> bool {
        mtime(&self.path) != self.last_mtime
    }

    pub fn set(&mut self, path: &str, value: Value) -> bool {
        let mut candidate = self.value.clone();
        if !set_path(&mut candidate, path, value) {
            return false;
        }
        let candidate = normalize(&candidate);
        if candidate == self.value {
            return false;
        }
        self.value = candidate;
        if let Err(err) = self.write() {
            log::warn!("config: can't save {} ({err})", self.path.display());
        }
        true
    }

    fn write(&mut self) -> io::Result<()> {
        let dir = self.path.parent().unwrap_or(Path::new("."));
        fs::create_dir_all(dir)?;
        let text = serde_json::to_string_pretty(&self.value).map_err(io::Error::other)? + "\n";
        write_atomic(&self.path, text.as_bytes())?;
        self.last_written = text;
        self.last_mtime = mtime(&self.path);
        Ok(())
    }
}

fn mtime(path: &Path) -> Option<SystemTime> {
    fs::metadata(path).and_then(|m| m.modified()).ok()
}

pub fn write_atomic(path: &Path, bytes: &[u8]) -> io::Result<()> {
    if let Some(dir) = path.parent() {
        fs::create_dir_all(dir)?;
    }
    let mut tmp = path.as_os_str().to_owned();
    tmp.push(".tmp");
    let tmp = PathBuf::from(tmp);
    fs::write(&tmp, bytes)?;
    fs::rename(&tmp, path)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn empty_file_gets_every_default() {
        assert_eq!(normalize(&json!({})), normalize(&defaults()));
        assert_eq!(normalize(&Value::Null)["position"]["anchor"], "center");
    }

    #[test]
    fn unknown_keys_are_kept() {
        let out = normalize(&json!({"myOwnKey": 1, "position": {"futureOption": true}}));
        assert_eq!(out["myOwnKey"], 1);
        assert_eq!(out["position"]["futureOption"], true);
    }

    #[test]
    fn wrong_types_fall_back_to_defaults() {
        let d = defaults();
        let out = normalize(&json!({"appearance": {"pillHeight": "tall", "glass": "yes"}, "tabs": "nook"}));
        assert_eq!(out["appearance"]["pillHeight"], d["appearance"]["pillHeight"]);
        assert_eq!(out["appearance"]["glass"], d["appearance"]["glass"]);
        assert_eq!(out["tabs"], d["tabs"]);
    }

    #[test]
    fn numbers_are_clamped_and_bools_are_not_numbers() {
        let out = normalize(&json!({"appearance": {"pillHeight": 500, "pillRadius": -3}, "position": {"offsetY": true}}));
        assert_eq!(out["appearance"]["pillHeight"], 56);
        assert_eq!(out["appearance"]["pillRadius"], 0);
        assert_eq!(out["position"]["offsetY"], defaults()["position"]["offsetY"]);
    }

    #[test]
    fn floats_are_rounded_to_ints() {
        let out = normalize(&json!({"appearance": {"pillHeight": 33.6}}));
        assert_eq!(out["appearance"]["pillHeight"], 34);
        assert!(Options::from_value(&out).appearance.pill_height == 34);
    }

    #[test]
    fn bad_anchor_and_links_are_cleaned() {
        let mut links = vec![json!({"name": "ok", "url": "https://example.org"}), json!({"name": "no target"}), json!("junk")];
        links.extend((0..12).map(|i| json!({"name": i.to_string(), "command": "true"})));
        let out = normalize(&json!({"position": {"anchor": "top"}, "links": links}));
        assert_eq!(out["position"]["anchor"], "center");
        let links = out["links"].as_array().unwrap();
        assert_eq!(links.len(), MAX_LINKS);
        assert_eq!(links[0]["name"], "ok");
        assert!(links.iter().all(is_valid_link));
    }

    #[test]
    fn bad_colors_fall_back() {
        let out = normalize(&json!({"appearance": {"accent": "#aé123", "background": "red"}}));
        assert_eq!(out["appearance"]["accent"], "#0a84ff");
        assert_eq!(out["appearance"]["background"], "#000000");
        assert_eq!(normalize(&json!({"appearance": {"accent": "#f0a"}}))["appearance"]["accent"], "#f0a");
    }

    #[test]
    fn nook_cards_keep_known_unique_and_never_empty() {
        let out = normalize(&json!({"windows": {"nookCards": ["stats", "bogus", "stats", "media"]}}));
        assert_eq!(out["windows"]["nookCards"], json!(["stats", "media"]));
        let out = normalize(&json!({"windows": {"nookCards": ["bogus"]}}));
        assert_eq!(out["windows"]["nookCards"], defaults()["windows"]["nookCards"]);
    }

    #[test]
    fn github_user_is_validated() {
        assert!(valid_github_user("octocat"));
        assert!(valid_github_user("a-b-c"));
        assert!(!valid_github_user("-bad"));
        assert!(!valid_github_user("bad-"));
        assert!(!valid_github_user("a--b"));
        assert!(!valid_github_user("../../etc"));
        assert!(!valid_github_user(&"x".repeat(40)));
        let out = normalize(&json!({"photo": {"github": "a/b", "source": "web"}}));
        assert_eq!(out["photo"]["github"], "");
        assert_eq!(out["photo"]["source"], "local");
    }

    #[test]
    fn linux_tabs_are_kept_when_toggling() {
        let v = normalize(&json!({"tabs": ["nook", "mirror", "notes"]}));
        assert_eq!(Options::from_value(&v).shown_tabs(), vec!["nook", "notes"]);
        let tabs = toggle_tab(&v, "timer").unwrap();
        assert_eq!(tabs, json!(["nook", "notes", "timer", "mirror"]));
        let v2 = normalize(&json!({"tabs": ["notes"]}));
        assert!(toggle_tab(&v2, "notes").is_none(), "last tab can't be hidden");
        let moved = move_tab(&v, "notes", -1).unwrap();
        assert_eq!(moved, json!(["notes", "nook", "mirror"]));
        assert!(move_tab(&v, "nook", -1).is_none());
    }

    #[test]
    fn v01_files_get_autostart_switched_on_once() {
        let mut old = json!({"windows": {"startWithWindows": false}});
        migrate(&mut old);
        assert_eq!(normalize(&old)["windows"]["startWithWindows"], true);
        let mut new = json!({"windows": {"startWithWindows": false, "reserveSpace": true}});
        migrate(&mut new);
        assert_eq!(normalize(&new)["windows"]["startWithWindows"], false);
    }

    #[test]
    fn set_path_only_walks_objects() {
        let mut v = normalize(&Value::Null);
        assert!(set_path(&mut v, "position.anchor", json!("left")));
        assert_eq!(v["position"]["anchor"], "left");
        assert!(!set_path(&mut v, "tabs.0", json!("x")));
        assert!(!set_path(&mut v, "nope.deeper", json!(1)));
    }

    #[test]
    fn file_round_trip_and_bad_json_keeps_settings() {
        let dir = std::env::temp_dir().join(format!("notchy-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        let mut file = ConfigFile::open(&dir);
        assert!(file.path().exists(), "defaults are written on first run");
        assert!(file.set("position.anchor", json!("right")));
        assert!(!file.set("position.anchor", json!("right")), "no-op set reports no change");
        let reopened = ConfigFile::open(&dir);
        assert_eq!(reopened.options().position.anchor, "right");

        fs::write(file.path(), "{ broken").unwrap();
        assert!(!file.reload());
        assert_eq!(file.options().position.anchor, "right");
        let _ = fs::remove_dir_all(&dir);
    }
}
