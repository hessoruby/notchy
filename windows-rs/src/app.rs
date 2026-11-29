use crate::config::{self, ConfigFile, Options};
use crate::events::{self, Calendar};
use crate::icons;
use crate::lyrics::{self, Lyrics};
use crate::notes::Notes;
use crate::platform::{self, AudioDevice, AutostartState, Event, MediaCommand, MediaState, Monitor, Pixels, Rect, Stats};
use crate::shelf::{self, Shelf};
use crate::timer::{FocusTimer, Lap};
use crate::*;
use chrono::{Datelike, Local, NaiveDate};
use serde_json::{json, Value};
use slint::{ComponentHandle, Image, ModelRc, SharedPixelBuffer, SharedString, Timer, TimerMode, VecModel};
use std::cell::{Cell, RefCell};
use std::collections::{HashMap, HashSet};
use std::path::PathBuf;
use std::rc::Rc;
use std::time::{Duration, Instant, SystemTime};

const PANEL_ROOM: f32 = 560.0;
const REMINDER_MINUTES: [i64; 6] = [-1, 0, 5, 15, 30, 60];
const GITHUB_REFRESH: Duration = Duration::from_secs(3600);

thread_local! {
    static APP: RefCell<Option<Rc<App>>> = const { RefCell::new(None) };
}

pub fn save_now() {
    APP.with(|a| {
        if let Ok(app) = a.try_borrow()
            && let Some(app) = app.as_ref()
                && let Ok(mut notes) = app.notes.try_borrow_mut() {
                    notes.flush();
                }
    });
}

pub fn deliver(event: Event) {
    let _ = slint::invoke_from_event_loop(move || {
        let app = APP.with(|a| a.borrow().clone());
        if let Some(app) = app {
            app.handle(event);
        }
    });
}

fn image_of(p: &Pixels) -> Image {
    Image::from_rgba8(SharedPixelBuffer::clone_from_slice(&p.rgba, p.width, p.height))
}

fn model<T: Clone + 'static>(v: Vec<T>) -> ModelRc<T> {
    ModelRc::new(VecModel::from(v))
}

fn strings(v: &[String]) -> ModelRc<SharedString> {
    model(v.iter().map(SharedString::from).collect())
}

fn parse_color(hex: &str, fallback: slint::Color) -> slint::Color {
    let h = hex.trim().trim_start_matches('#');
    if !config::valid_hex_color(&format!("#{h}")) {
        return fallback;
    }
    let full: String = if h.len() == 3 { h.chars().flat_map(|c| [c, c]).collect() } else { h.to_owned() };
    let n = |i: usize| u8::from_str_radix(&full[i..i + 2], 16).unwrap_or(0);
    match full.len() {
        6 => slint::Color::from_rgb_u8(n(0), n(2), n(4)),
        8 => slint::Color::from_argb_u8(n(6), n(0), n(2), n(4)),
        _ => fallback,
    }
}

pub fn is_url(target: &str) -> bool {
    let t = target.trim();
    match t.find(':') {
        Some(i) if i >= 2 => {
            t[..i].chars().all(|c| c.is_ascii_alphanumeric() || matches!(c, '+' | '.' | '-'))
                && t[..1].chars().all(|c| c.is_ascii_alphabetic())
                && !t.contains(' ')
        }
        _ => false,
    }
}

struct Isle {
    monitor: RefCell<Monitor>,
    ui: Island,
    hwnd: Cell<isize>,
    hidden: Cell<bool>,
    applied: Cell<Option<(Rect, Rect)>>,
    settle: Timer,
}

#[derive(Default)]
struct LyricsState {
    wanted: bool,
    key: String,
    lyrics: Option<Lyrics>,
    status: String,
}

#[derive(Default)]
struct PhotoState {
    generation: u64,
    image: Option<Image>,
    title: String,
    subtitle: String,
    folder: Vec<PathBuf>,
    index: usize,
    github_fetched: Option<(String, Instant)>,
    loaded_path: String,
}

pub struct App {
    cfg: RefCell<ConfigFile>,
    opts: RefCell<Options>,
    islands: RefCell<Vec<Rc<Isle>>>,
    tray: RefCell<Option<Tray>>,
    notes: RefCell<Notes>,
    cal: RefCell<Calendar>,
    cal_view: Cell<(i32, u32)>,
    cal_selected: Cell<NaiveDate>,
    cal_message: RefCell<String>,
    shelf: RefCell<Shelf>,
    thumbs: RefCell<HashMap<PathBuf, Image>>,
    timer: RefCell<FocusTimer>,
    media: RefCell<Option<MediaState>>,
    media_at: Cell<Instant>,
    art: RefCell<Option<Image>>,
    volume: Cell<(f32, bool, bool)>,
    mic: Cell<(bool, bool)>,
    radios: Cell<(Option<bool>, Option<bool>)>,
    brightness: Cell<Option<f32>>,
    stats: Cell<Stats>,
    outputs: RefCell<Vec<AudioDevice>>,
    armed: Cell<bool>,
    was_charging: Cell<Option<bool>>,
    was_low: Cell<bool>,
    flash_timer: Timer,
    lyrics: RefCell<LyricsState>,
    photo: RefCell<PhotoState>,
    wallpaper: RefCell<(String, Option<Image>)>,
    fullscreen: RefCell<HashSet<String>>,
    note_save: Timer,
    place_debounce: Timer,
    timers: RefCell<Vec<Timer>>,
}

impl App {
    pub fn new() -> Rc<App> {
        let cfg = ConfigFile::open(&config::config_dir());
        let opts = cfg.options();
        let data = config::data_dir();
        let today = Local::now().date_naive();
        let app = Rc::new(App {
            timer: RefCell::new(FocusTimer::new(opts.timer.clone())),
            opts: RefCell::new(opts),
            cfg: RefCell::new(cfg),
            islands: RefCell::new(Vec::new()),
            tray: RefCell::new(None),
            notes: RefCell::new(Notes::open(&data)),
            cal: RefCell::new(Calendar::open(&data)),
            cal_view: Cell::new((today.year(), today.month())),
            cal_selected: Cell::new(today),
            cal_message: RefCell::new(String::new()),
            shelf: RefCell::new(Shelf::open(&data)),
            thumbs: RefCell::new(HashMap::new()),
            media: RefCell::new(None),
            media_at: Cell::new(Instant::now()),
            art: RefCell::new(None),
            volume: Cell::new((0.0, false, false)),
            mic: Cell::new((false, false)),
            radios: Cell::new((None, None)),
            brightness: Cell::new(None),
            stats: Cell::new(Stats::default()),
            outputs: RefCell::new(Vec::new()),
            armed: Cell::new(false),
            was_charging: Cell::new(None),
            was_low: Cell::new(false),
            flash_timer: Timer::default(),
            lyrics: RefCell::new(LyricsState::default()),
            photo: RefCell::new(PhotoState::default()),
            wallpaper: RefCell::new((String::new(), None)),
            fullscreen: RefCell::new(HashSet::new()),
            note_save: Timer::default(),
            place_debounce: Timer::default(),
            timers: RefCell::new(Vec::new()),
        });
        APP.with(|a| *a.borrow_mut() = Some(app.clone()));
        app
    }

    pub fn start(self: &Rc<Self>) {
        self.self_heal_autostart();
        self.place_all();
        self.make_tray();
        self.apply_config();
        self.load_shelf_thumbs();

        platform::start_media();
        platform::start_audio();
        platform::start_radios();
        platform::start_brightness();

        let weak = Rc::downgrade(self);
        Timer::single_shot(Duration::from_millis(2500), move || {
            if let Some(app) = weak.upgrade() {
                app.armed.set(true);
            }
        });
        self.every(Duration::from_secs(1), |app| app.tick());
        self.every(Duration::from_secs(2), |app| app.poll_stats());
        self.every(Duration::from_secs(30), |app| app.check_reminders());
        self.poll_stats();
    }

    fn every(self: &Rc<Self>, interval: Duration, f: impl Fn(&Rc<App>) + 'static) {
        let weak = Rc::downgrade(self);
        let t = Timer::default();
        t.start(TimerMode::Repeated, interval, move || {
            if let Some(app) = weak.upgrade() {
                f(&app);
            }
        });
        self.timers.borrow_mut().push(t);
    }

    fn each(&self, f: impl Fn(&Island)) {
        for isle in self.islands.borrow().iter() {
            f(&isle.ui);
        }
    }

    fn any_expanded(&self) -> bool {
        self.islands.borrow().iter().any(|i| i.ui.get_expanded())
    }

    fn wanted_monitors(&self) -> Vec<Monitor> {
        let all = platform::monitors();
        let names: Vec<String> =
            self.opts.borrow().position.screens.iter().filter_map(|v| v.as_str().map(str::to_owned)).collect();
        let picked: Vec<Monitor> = if names.is_empty() {
            all.clone()
        } else {
            all.iter()
                .filter(|m| names.iter().any(|n| m.name.eq_ignore_ascii_case(n) || m.name.ends_with(n.as_str())))
                .cloned()
                .collect()
        };
        if picked.is_empty() { all } else { picked }
    }

    fn place_all(self: &Rc<Self>) {
        let mut created = false;
        let wanted = self.wanted_monitors();
        let names: Vec<String> = wanted.iter().map(|m| m.name.clone()).collect();
        self.islands.borrow_mut().retain(|isle| {
            let keep = names.contains(&isle.monitor.borrow().name);
            if !keep {
                let _ = isle.ui.hide();
            }
            keep
        });
        platform::release_appbars_except(&names);
        for m in wanted {
            let existing = self.islands.borrow().iter().find(|i| i.monitor.borrow().name == m.name).cloned();
            let isle = match existing {
                Some(isle) => {
                    *isle.monitor.borrow_mut() = m.clone();
                    isle
                }
                None => match self.create_island(m.clone()) {
                    Some(isle) => {
                        created = true;
                        isle
                    }
                    None => continue,
                },
            };
            self.place(&isle);
        }
        if created {
            self.push_everything();
        }
    }

    fn place(&self, isle: &Rc<Isle>) {
        let m = isle.monitor.borrow().clone();
        let opts = self.opts.borrow();
        let scale = m.scale.max(0.5);
        let fullscreen = self.fullscreen.borrow().contains(&m.name) && opts.behavior.hide_in_fullscreen;
        let reserve_px = ((opts.position.offset_y + opts.appearance.pill_height + 6) as f32 * scale).ceil() as i32;
        let top = platform::reserve_top(&m, reserve_px, opts.windows.reserve_space && !fullscreen);
        let width = m.rect.w as f32 / scale;
        let height = (opts.position.offset_y as f32 + PANEL_ROOM).min(m.rect.h as f32 / scale);
        isle.ui.set_monitor_width(width);
        isle.ui.set_monitor_height(m.rect.h as f32 / scale);
        isle.ui.set_window_top_offset((top - m.rect.y) as f32 / scale);
        isle.ui.window().set_size(slint::LogicalSize::new(width, height));
        isle.ui.window().set_position(slint::PhysicalPosition::new(m.rect.x, top));
        if fullscreen {
            if !isle.hidden.get() {
                let _ = isle.ui.hide();
                isle.hidden.set(true);
            }
        } else if isle.hidden.get() || isle.hwnd.get() == 0 {
            isle.hidden.set(false);
            let _ = isle.ui.show();
            self.after_show(isle);
        }
    }

    fn after_show(&self, isle: &Rc<Isle>) {
        fn attempt(weak: std::rc::Weak<Isle>, tries: u32) {
            let Some(isle) = weak.upgrade() else { return };
            match native_handle(&isle.ui) {
                Some(h) => {
                    isle.hwnd.set(h);
                    isle.applied.set(None);
                    platform::setup_island_window(h);
                    update_region(&isle);
                }
                None if tries < 100 => {
                    Timer::single_shot(Duration::from_millis(20), move || attempt(weak, tries + 1));
                }
                None => log::error!("island window never got a native handle"),
            }
        }
        attempt(Rc::downgrade(isle), 0);
    }

    fn create_island(self: &Rc<Self>, monitor: Monitor) -> Option<Rc<Isle>> {
        let ui = match Island::new() {
            Ok(ui) => ui,
            Err(err) => {
                log::error!("can't create the island window: {err}");
                return None;
            }
        };
        let isle = Rc::new(Isle {
            monitor: RefCell::new(monitor),
            ui,
            hwnd: Cell::new(0),
            hidden: Cell::new(false),
            applied: Cell::new(None),
            settle: Timer::default(),
        });
        self.wire(&isle);
        self.islands.borrow_mut().push(isle.clone());
        Some(isle)
    }

    fn wire(self: &Rc<Self>, isle: &Rc<Isle>) {
        use slint::winit_030::winit::event::WindowEvent;
        use slint::winit_030::{EventResult, WinitWindowAccessor};

        let a = isle.ui.global::<Actions>();
        let w = Rc::downgrade(self);
        macro_rules! on {
            ($setter:ident, |$app:ident $(, $arg:ident)*| $body:expr) => {{
                let w = w.clone();
                a.$setter(move |$($arg),*| {
                    if let Some($app) = w.upgrade() {
                        $body
                    }
                });
            }};
        }

        let isle_w = Rc::downgrade(isle);
        a.on_region_changed(move || {
            if let Some(isle) = isle_w.upgrade() {
                update_region(&isle);
            }
        });
        let isle_w = Rc::downgrade(isle);
        a.on_activate_window(move || {
            if let Some(isle) = isle_w.upgrade() {
                platform::activate_window(isle.hwnd.get());
            }
        });

        on!(on_media_toggle, |app| app.media_cmd(MediaCommand::Toggle));
        on!(on_media_next, |app| app.media_cmd(MediaCommand::Next));
        on!(on_media_previous, |app| app.media_cmd(MediaCommand::Previous));
        on!(on_media_seek, |app, s| app.media_cmd(MediaCommand::Seek(s.max(0.0) as u32)));
        on!(on_media_shuffle, |app, on| app.media_cmd(MediaCommand::Shuffle(on)));
        on!(on_set_output, |_app, id| platform::set_default_device(&id));
        on!(on_lyrics_wanted, |app, on| app.set_lyrics_wanted(on));
        on!(on_set_volume, |app, v| {
            platform::set_volume(v);
            let (_, _, avail) = app.volume.get();
            app.volume.set((v, false, avail));
            app.push_volume();
        });
        on!(on_toggle_mute, |app| platform::set_muted(!app.volume.get().1));
        on!(on_set_brightness, |app, v| {
            platform::set_brightness(v);
            app.brightness.set(Some(v));
            app.push_controls();
        });
        on!(on_toggle_mic, |app| platform::set_mic_muted(!app.mic.get().0));
        on!(on_toggle_wifi, |app| platform::set_radio(true, !app.radios.get().0.unwrap_or(false)));
        on!(on_toggle_bluetooth, |app| platform::set_radio(false, !app.radios.get().1.unwrap_or(false)));
        on!(on_panel_opened, |app| app.panel_opened());
        on!(on_timer_toggle, |app| {
            app.timer.borrow_mut().toggle(Instant::now());
            app.push_timer();
        });
        on!(on_timer_reset, |app| {
            app.timer.borrow_mut().reset();
            app.push_timer();
        });
        on!(on_todo_add, |app, text| {
            app.notes.borrow_mut().add(&text);
            app.push_notes();
        });
        on!(on_todo_toggle, |app, i| {
            app.notes.borrow_mut().toggle(i.max(0) as usize);
            app.push_notes();
        });
        on!(on_todo_remove, |app, i| {
            app.notes.borrow_mut().remove(i.max(0) as usize);
            app.push_notes();
        });
        on!(on_todo_clear_done, |app| {
            app.notes.borrow_mut().clear_done();
            app.push_notes();
        });
        on!(on_note_edited, |app, text| app.note_edited(&text));
        on!(on_launch, |app, i| app.launch(i.max(0) as usize));
        on!(on_photo_clicked, |app| app.photo_clicked());
        on!(on_shelf_open, |app, i| {
            if let Some(p) = app.shelf.borrow().files.get(i.max(0) as usize) {
                platform::open_path(p);
            }
        });
        on!(on_shelf_remove, |app, i| {
            app.shelf.borrow_mut().remove(i.max(0) as usize);
            app.push_shelf();
        });
        on!(on_shelf_clear, |app| {
            app.shelf.borrow_mut().clear();
            app.push_shelf();
        });
        on!(on_shelf_drag, |app, i| {
            if let Some(p) = app.shelf.borrow().files.get(i.max(0) as usize).cloned() {
                Timer::single_shot(Duration::ZERO, move || platform::drag_out(&p));
            }
        });
        on!(on_calendar_shift, |app, d| {
            let (y, m) = app.cal_view.get();
            app.cal_view.set(events::shift_month(y, m, d));
            app.push_calendar();
        });
        on!(on_calendar_select, |app, i| app.calendar_select(i));
        on!(on_event_add, |app, title, time, rem| app.event_add(&title, &time, rem));
        on!(on_event_remove, |app, id| {
            app.cal.borrow_mut().remove(&id);
            app.push_calendar();
        });
        on!(on_set_option, |app, path, value| app.set_option(&path, &value));
        on!(on_set_bool, |app, path, value| app.set_value(&path, json!(value)));
        on!(on_set_int, |app, path, value| app.set_value(&path, json!(value)));
        on!(on_toggle_tab, |app, tab| {
            let v = app.cfg.borrow().value.clone();
            if let Some(tabs) = config::toggle_tab(&v, &tab) {
                app.set_value("tabs", tabs);
            }
        });
        on!(on_move_tab, |app, tab, d| {
            let v = app.cfg.borrow().value.clone();
            if let Some(tabs) = config::move_tab(&v, &tab, d as i64) {
                app.set_value("tabs", tabs);
            }
        });
        on!(on_toggle_card, |app, card| app.toggle_card(&card));
        on!(on_move_card, |app, card, d| app.move_card(&card, d));
        on!(on_set_link, |app, i, key, value| app.set_link(i, &key, &value));
        on!(on_add_link, |app| {
            let mut links = app.cfg.borrow().value["links"].as_array().cloned().unwrap_or_default();
            links.push(json!({"name": "New", "icon": "star", "url": "https://example.org"}));
            app.set_value("links", Value::Array(links));
        });
        on!(on_remove_link, |app, i| {
            let mut links = app.cfg.borrow().value["links"].as_array().cloned().unwrap_or_default();
            if (i as usize) < links.len() {
                links.remove(i as usize);
                app.set_value("links", Value::Array(links));
            }
        });
        on!(on_set_autostart, |app, on| app.set_autostart(on));
        on!(on_pick_photo, |app, folder| app.pick_photo(folder));
        on!(on_open_config, |app| platform::open_path(app.cfg.borrow().path()));
        on!(on_open_data, |_app| platform::open_path(&config::data_dir()));

        let isle_w = Rc::downgrade(isle);
        let app_w = Rc::downgrade(self);
        isle.ui.window().on_winit_window_event(move |_win, event| {
            let (Some(isle), Some(app)) = (isle_w.upgrade(), app_w.upgrade()) else { return EventResult::Propagate };
            match event {
                WindowEvent::CursorEntered { .. } => isle.ui.set_window_hovered(true),
                WindowEvent::CursorLeft { .. } => isle.ui.set_window_hovered(false),
                WindowEvent::HoveredFile(_) => {
                    app.each(|ui| ui.global::<State>().set_file_hover(true));
                    isle.ui.invoke_open_tab("tray".into());
                }
                WindowEvent::HoveredFileCancelled => app.each(|ui| ui.global::<State>().set_file_hover(false)),
                WindowEvent::DroppedFile(path) => {
                    app.each(|ui| ui.global::<State>().set_file_hover(false));
                    app.shelf.borrow_mut().add(std::slice::from_ref(path));
                    app.load_shelf_thumbs();
                    app.push_shelf();
                }
                _ => {}
            }
            EventResult::Propagate
        });
    }

    fn media_cmd(&self, cmd: MediaCommand) {
        platform::media_command(cmd);
    }

    fn panel_opened(&self) {
        platform::refresh_brightness();
        if self.shelf.borrow_mut().prune() {
            self.push_shelf();
        }
        self.push_stats();
    }

    fn note_edited(self: &Rc<Self>, text: &str) {
        self.notes.borrow_mut().set_note(text);
        let weak = Rc::downgrade(self);
        self.note_save.start(TimerMode::SingleShot, Duration::from_millis(600), move || {
            if let Some(app) = weak.upgrade() {
                app.notes.borrow_mut().flush();
            }
        });
    }

    fn launch(&self, index: usize) {
        let opts = self.opts.borrow();
        let Some(link) = opts.links.get(index) else { return };
        if let Some(url) = link.url.as_deref().filter(|u| !u.trim().is_empty()) {
            platform::open(url.trim());
        } else if let Some(cmd) = link.command.as_deref().filter(|c| !c.trim().is_empty()) {
            platform::run_command(cmd.trim());
        }
    }

    fn set_value(self: &Rc<Self>, path: &str, value: Value) {
        let changed = self.cfg.borrow_mut().set(path, value);
        if changed {
            self.apply_config();
        }
    }

    fn set_option(self: &Rc<Self>, path: &str, value: &str) {
        let v = value.trim();
        match path {
            "position.screens" => {
                let list: Vec<Value> = v.split(',').map(str::trim).filter(|s| !s.is_empty()).map(|s| json!(s)).collect();
                self.set_value(path, Value::Array(list));
            }
            "appearance.background" | "appearance.accent" => {
                if config::valid_hex_color(v) {
                    self.set_value(path, json!(v.to_ascii_lowercase()));
                } else {
                    self.push_settings();
                }
            }
            "photo.github" => {
                let user = v.trim_start_matches('@');
                if user.is_empty() || config::valid_github_user(user) {
                    self.set_value(path, json!(user));
                } else {
                    self.push_settings();
                }
            }
            _ => self.set_value(path, json!(v)),
        }
    }

    fn set_link(self: &Rc<Self>, index: i32, key: &str, value: &str) {
        let mut links = self.cfg.borrow().value["links"].as_array().cloned().unwrap_or_default();
        let Some(link) = links.get_mut(index.max(0) as usize).and_then(Value::as_object_mut) else { return };
        let value = value.trim();
        if key == "target" {
            link.remove("url");
            link.remove("command");
            if !value.is_empty() {
                link.insert(if is_url(value) { "url" } else { "command" }.into(), json!(value));
            } else {
                return;
            }
        } else {
            link.insert(key.into(), json!(value));
        }
        self.set_value("links", Value::Array(links));
    }

    fn toggle_card(self: &Rc<Self>, card: &str) {
        let mut cards = self.opts.borrow().windows.nook_cards.clone();
        if let Some(i) = cards.iter().position(|c| c == card) {
            if cards.len() == 1 {
                return;
            }
            cards.remove(i);
        } else {
            cards.push(card.to_owned());
        }
        self.set_value("windows.nookCards", json!(cards));
    }

    fn move_card(self: &Rc<Self>, card: &str, delta: i32) {
        let mut cards = self.opts.borrow().windows.nook_cards.clone();
        let Some(i) = cards.iter().position(|c| c == card) else { return };
        let j = i as i32 + delta;
        if j < 0 || j as usize >= cards.len() {
            return;
        }
        let c = cards.remove(i);
        cards.insert(j as usize, c);
        self.set_value("windows.nookCards", json!(cards));
    }

    fn apply_config(self: &Rc<Self>) {
        let opts = self.cfg.borrow().options();
        let old = self.opts.replace(opts.clone());
        self.timer.borrow_mut().set_options(opts.timer.clone());
        let placement_changed = old.position != opts.position
            || old.appearance.pill_height != opts.appearance.pill_height
            || old.windows.reserve_space != opts.windows.reserve_space
            || old.behavior.hide_in_fullscreen != opts.behavior.hide_in_fullscreen;
        if placement_changed {
            self.place_all();
        }
        if old.photo != opts.photo || self.photo.borrow().loaded_path.is_empty() {
            self.load_photo();
        }
        self.load_wallpaper();
        self.push_config();
        self.push_settings();
        self.push_timer();
    }

    fn self_heal_autostart(&self) {
        let want = self.opts.borrow().windows.start_with_windows;
        #[cfg(windows)]
        {
            if want {
                platform::set_autostart_with(true, false);
            } else if platform::autostart() != AutostartState::Off {
                platform::set_autostart_with(false, false);
            }
        }
        #[cfg(not(windows))]
        let _ = want;
    }

    fn set_autostart(self: &Rc<Self>, on: bool) {
        platform::set_autostart(on);
        self.set_value("windows.startWithWindows", json!(on));
        self.push_settings();
    }

    fn push_everything(&self) {
        self.push_config();
        self.push_settings();
        self.push_media();
        self.push_volume();
        self.push_controls();
        self.push_stats();
        self.push_timer();
        self.push_notes();
        self.push_shelf();
        self.push_photo();
        self.push_lyrics();
        self.push_calendar();
        self.push_outputs();
        self.push_wallpaper();
        self.push_tray();
    }

    fn push_config(&self) {
        let o = self.opts.borrow();
        let accent = parse_color(&o.appearance.accent, slint::Color::from_rgb_u8(0x0a, 0x84, 0xff));
        let base = parse_color(&o.appearance.background, slint::Color::from_rgb_u8(0, 0, 0));
        let tabs: Vec<TabInfo> = o
            .shown_tabs()
            .iter()
            .map(|id| {
                let (glyph, label) = match id.as_str() {
                    "nook" => ('\u{E80F}', "Nook"),
                    "music" => ('\u{EC4F}', "Music"),
                    "calendar" => ('\u{E787}', "Calendar"),
                    "tray" => ('\u{ED25}', "Tray"),
                    "notes" => ('\u{E9D5}', "Notes"),
                    "timer" => ('\u{E916}', "Timer"),
                    _ => ('\u{E713}', "Settings"),
                };
                TabInfo { id: id.into(), glyph: glyph.to_string().into(), label: label.into() }
            })
            .collect();
        let links: Vec<LinkInfo> = o
            .links
            .iter()
            .map(|l| {
                let url = l.url.is_some();
                let name = if l.name.is_empty() { l.url.clone().or(l.command.clone()).unwrap_or_default() } else { l.name.clone() };
                LinkInfo { name: name.into(), glyph: icons::glyph(&l.icon, url).into() }
            })
            .collect();
        let font = if o.appearance.font_family.trim().is_empty() {
            platform::text_font().to_owned()
        } else {
            o.appearance.font_family.clone()
        };
        let tabs = model(tabs);
        let links = model(links);
        let cards = strings(&o.windows.nook_cards);
        self.each(|ui| {
            let t = ui.global::<Theme>();
            t.set_accent(accent);
            t.set_base(base);
            t.set_pill_height(o.appearance.pill_height as f32);
            t.set_idle_width(o.appearance.idle_width as f32);
            t.set_pill_radius(o.appearance.pill_radius as f32);
            t.set_expanded_radius(o.appearance.expanded_radius as f32);
            t.set_top_gap(o.position.offset_y as f32);
            t.set_icon_font(platform::icon_font().into());
            t.set_text_font(font.as_str().into());
            t.set_glass(o.appearance.glass);
            let s = ui.global::<State>();
            s.set_tabs(tabs.clone());
            s.set_anchor(o.position.anchor.as_str().into());
            s.set_margin_x(o.position.margin_x as f32);
            s.set_tucked(o.position.tucked);
            s.set_open_on_hover(o.behavior.open_on_hover);
            s.set_hover_delay(o.behavior.hover_open_delay.max(1));
            s.set_close_delay(o.behavior.close_delay.max(1));
            s.set_gestures(o.behavior.gestures);
            s.set_activity_line(o.appearance.activity_line);
            s.set_show_media_activity(o.activities.media);
            s.set_nook_cards(cards.clone());
            s.set_battery_low(o.battery.low as i32);
            s.set_links(links.clone());
            s.set_timer_focus_minutes((o.timer.focus / 60) as i32);
        });
    }

    fn push_settings(&self) {
        let o = self.opts.borrow();
        let autostart = match platform::autostart() {
            AutostartState::On => "on",
            AutostartState::Off => "off",
            AutostartState::BlockedByWindows => "blocked",
        };
        let tabs_shown = o.shown_tabs();
        let all_tabs: Vec<OrderItem> = [
            ("nook", "Nook"),
            ("music", "Music"),
            ("calendar", "Calendar"),
            ("tray", "Tray"),
            ("notes", "Notes"),
            ("timer", "Timer"),
            ("settings", "Settings"),
        ]
        .iter()
        .map(|(v, l)| OrderItem { value: (*v).into(), label: (*l).into(), pos: tabs_shown.iter().position(|t| t == v).map_or(-1, |p| p as i32) })
        .collect();
        let mut all_tabs = all_tabs;
        all_tabs.sort_by_key(|t| if t.pos < 0 { 100 } else { t.pos });
        let mut all_cards: Vec<OrderItem> = [
            ("media", "Now playing"),
            ("controls", "Quick controls"),
            ("photo", "Photo / GitHub"),
            ("stats", "System"),
            ("launcher", "Shortcuts"),
        ]
        .iter()
        .map(|(v, l)| OrderItem {
            value: (*v).into(),
            label: (*l).into(),
            pos: o.windows.nook_cards.iter().position(|c| c == v).map_or(-1, |p| p as i32),
        })
        .collect();
        all_cards.sort_by_key(|c| if c.pos < 0 { 100 } else { c.pos });
        let screens: Vec<String> = o.position.screens.iter().filter_map(|v| v.as_str().map(str::to_owned)).collect();
        let link_targets: Vec<String> = o.links.iter().map(|l| l.url.clone().or(l.command.clone()).unwrap_or_default()).collect();
        let link_icons: Vec<String> = o.links.iter().map(|l| l.icon.clone()).collect();
        let link_names: Vec<String> = o.links.iter().map(|l| l.name.clone()).collect();
        let (all_tabs, all_cards) = (model(all_tabs), model(all_cards));
        let (lt, li, ln) = (strings(&link_targets), strings(&link_icons), strings(&link_names));
        let config_path = self.cfg.borrow().path().display().to_string();
        let data_path = config::data_dir().display().to_string();
        for isle in self.islands.borrow().iter() {
            let s = isle.ui.global::<State>();
            s.set_config_path(config_path.as_str().into());
            s.set_data_path(data_path.as_str().into());
            s.set_pill_height_value(o.appearance.pill_height as i32);
            s.set_idle_width_value(o.appearance.idle_width as i32);
            s.set_pill_radius_value(o.appearance.pill_radius as i32);
            s.set_expanded_radius_value(o.appearance.expanded_radius as i32);
            s.set_offset_y_value(o.position.offset_y as i32);
            s.set_margin_x_value(o.position.margin_x as i32);
            s.set_hover_delay_value(o.behavior.hover_open_delay as i32);
            s.set_close_delay_value(o.behavior.close_delay as i32);
            s.set_break_minutes((o.timer.break_time / 60) as i32);
            s.set_long_break_minutes((o.timer.long_break / 60) as i32);
            s.set_cycles(o.timer.cycles_before_long_break as i32);
            s.set_glass_on(o.appearance.glass);
            s.set_accent_value(o.appearance.accent.as_str().into());
            s.set_background_value(o.appearance.background.as_str().into());
            s.set_font_value(o.appearance.font_family.as_str().into());
            s.set_wallpaper_value(o.appearance.wallpaper_path.as_str().into());
            s.set_screens_value(screens.join(", ").into());
            s.set_photo_path_value(o.photo.path.as_str().into());
            s.set_github_value(o.photo.github.as_str().into());
            s.set_slideshow_value(o.photo.slideshow_seconds as i32);
            s.set_photo_source(o.photo.source.as_str().into());
            s.set_act_media(o.activities.media);
            s.set_act_volume(o.activities.volume);
            s.set_act_brightness(o.activities.brightness);
            s.set_act_charging(o.activities.charging);
            s.set_act_battery(o.activities.battery);
            s.set_act_calendar(o.activities.calendar);
            s.set_battery_critical(o.battery.critical as i32);
            s.set_reserve_space(o.windows.reserve_space);
            s.set_hide_fullscreen(o.behavior.hide_in_fullscreen);
            s.set_autostart(autostart.into());
            s.set_all_tabs(all_tabs.clone());
            s.set_all_cards(all_cards.clone());
            s.set_this_screen(isle.monitor.borrow().name.as_str().into());
            s.set_link_targets(lt.clone());
            s.set_link_icons(li.clone());
            s.set_link_names(ln.clone());
        }
        if let Some(tray) = self.tray.borrow().as_ref() {
            tray.set_autostart_on(autostart == "on");
        }
    }

    fn media_now(&self) -> Option<MediaState> {
        let mut m = self.media.borrow().clone()?;
        if m.playing {
            m.position += self.media_at.get().elapsed().as_secs_f64();
            if m.length > 0.0 {
                m.position = m.position.min(m.length);
            }
        }
        Some(m)
    }

    fn push_media(&self) {
        let m = self.media_now();
        let art = self.art.borrow().clone();
        let info = match &m {
            Some(m) if !m.title.is_empty() => MediaInfo {
                has: true,
                title: m.title.as_str().into(),
                artist: m.artist.as_str().into(),
                playing: m.playing,
                length: m.length as f32,
                can_seek: m.can_seek,
                has_shuffle: m.shuffle.is_some(),
                shuffle: m.shuffle.unwrap_or(false),
                has_art: art.is_some(),
                art: art.unwrap_or_default(),
            },
            _ => MediaInfo::default(),
        };
        let position = m.map_or(0.0, |m| m.position as f32);
        self.each(|ui| {
            let s = ui.global::<State>();
            s.set_media(info.clone());
            s.set_media_position(position);
        });
    }

    fn push_media_position(&self) {
        let position = self.media_now().map_or(0.0, |m| m.position as f32);
        self.each(|ui| ui.global::<State>().set_media_position(position));
    }

    fn push_volume(&self) {
        let (level, muted, avail) = self.volume.get();
        self.each(|ui| {
            let s = ui.global::<State>();
            s.set_volume(level);
            s.set_muted(muted);
            s.set_volume_available(avail);
        });
    }

    fn push_controls(&self) {
        let (mic_muted, mic_avail) = self.mic.get();
        let (wifi, bt) = self.radios.get();
        let bright = self.brightness.get();
        self.each(|ui| {
            let s = ui.global::<State>();
            s.set_mic_muted(mic_muted);
            s.set_mic_available(mic_avail);
            s.set_wifi_available(wifi.is_some());
            s.set_wifi_on(wifi.unwrap_or(false));
            s.set_bt_available(bt.is_some());
            s.set_bt_on(bt.unwrap_or(false));
            s.set_brightness_available(bright.is_some());
            s.set_brightness(bright.unwrap_or(0.0));
        });
    }

    fn push_stats(&self) {
        let st = self.stats.get();
        self.each(|ui| {
            let s = ui.global::<State>();
            s.set_cpu(st.cpu);
            s.set_memory(st.memory);
            s.set_battery_available(st.battery.is_some());
            s.set_battery(st.battery.unwrap_or(1.0));
            s.set_charging(st.charging);
        });
    }

    fn push_timer(&self) {
        let t = self.timer.borrow();
        let (running, on_break, left, lap) = (t.running(), t.on_break(), t.seconds_left() as i32, t.lap_length() as i32);
        self.each(|ui| {
            let s = ui.global::<State>();
            s.set_timer_running(running);
            s.set_timer_on_break(on_break);
            s.set_timer_left(left);
            s.set_timer_lap(lap);
        });
    }

    fn push_notes(&self) {
        let n = self.notes.borrow();
        let todos = model(n.todos.iter().map(|t| TodoInfo { content: t.content.as_str().into(), done: t.done }).collect());
        let note: SharedString = n.note.as_str().into();
        self.each(|ui| {
            let s = ui.global::<State>();
            s.set_todos(todos.clone());
            if s.get_note() != note {
                s.set_note(note.clone());
            }
        });
    }

    fn push_shelf(&self) {
        let thumbs = self.thumbs.borrow();
        let items: Vec<ShelfItem> = self
            .shelf
            .borrow()
            .files
            .iter()
            .map(|p| {
                let kind = shelf::kind_of(p);
                let thumb = thumbs.get(p).cloned();
                ShelfItem {
                    name: p.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default().into(),
                    glyph: icons::for_kind(kind).into(),
                    is_image: thumb.is_some(),
                    thumb: thumb.unwrap_or_default(),
                }
            })
            .collect();
        let items = model(items);
        self.each(|ui| ui.global::<State>().set_shelf(items.clone()));
    }

    fn load_shelf_thumbs(&self) {
        let files = self.shelf.borrow().files.clone();
        let have = self.thumbs.borrow();
        for p in files {
            if shelf::kind_of(&p) == shelf::Kind::Image && !have.contains_key(&p) {
                platform::load_image_async(format!("thumb:{}", p.display()), p, 96, false);
            }
        }
    }

    fn push_photo(&self) {
        let p = self.photo.borrow();
        let (has, img) = match &p.image {
            Some(i) => (true, i.clone()),
            None => (false, Image::default()),
        };
        let (title, subtitle) = (SharedString::from(p.title.as_str()), SharedString::from(p.subtitle.as_str()));
        self.each(|ui| {
            let s = ui.global::<State>();
            s.set_has_photo(has);
            s.set_photo(img.clone());
            s.set_photo_title(title.clone());
            s.set_photo_subtitle(subtitle.clone());
        });
    }

    fn push_lyrics(&self) {
        let l = self.lyrics.borrow();
        let (lines, plain): (Vec<String>, String) = match &l.lyrics {
            Some(Lyrics::Synced(v)) => (v.iter().map(|x| x.text.clone()).collect(), String::new()),
            Some(Lyrics::Plain(p)) => (Vec::new(), p.clone()),
            _ => (Vec::new(), String::new()),
        };
        let lines = strings(&lines);
        let status: SharedString = l.status.as_str().into();
        self.each(|ui| {
            let s = ui.global::<State>();
            s.set_lyrics_status(status.clone());
            s.set_lyrics(lines.clone());
            s.set_lyrics_plain(plain.as_str().into());
        });
        drop(l);
        self.push_lyrics_index();
    }

    fn push_lyrics_index(&self) {
        let idx = match (&self.lyrics.borrow().lyrics, self.media_now()) {
            (Some(Lyrics::Synced(lines)), Some(m)) => lyrics::current_index(lines, m.position),
            _ => -1,
        };
        self.each(|ui| ui.global::<State>().set_lyrics_index(idx));
    }

    fn push_calendar(&self) {
        let today = Local::now().date_naive();
        let (y, m) = self.cal_view.get();
        let selected = self.cal_selected.get();
        let week_start = platform::week_start();
        let cal = self.cal.borrow();
        let grid = events::month_grid(y, m, week_start, today, &cal.events);
        let days: Vec<DayCell> = grid
            .iter()
            .map(|c| DayCell {
                day: c.date.day() as i32,
                in_month: c.in_month,
                today: c.today,
                selected: c.date == selected,
                has_events: c.has_events,
                weekend: matches!(c.date.weekday(), chrono::Weekday::Sat | chrono::Weekday::Sun),
            })
            .collect();
        let first = NaiveDate::from_ymd_opt(y, m, 1).unwrap_or(today);
        let month_label = if y == today.year() { first.format("%B").to_string() } else { first.format("%B %Y").to_string() };
        let letters = ["M", "T", "W", "T", "F", "S", "S"];
        let start = week_start.num_days_from_monday() as usize;
        let weekdays: Vec<String> = (0..7).map(|i| letters[(start + i) % 7].to_owned()).collect();
        let day_events: Vec<EventInfo> = cal
            .on(selected)
            .iter()
            .map(|e| {
                let reminder = match e.reminder_minutes {
                    r if r < 0 => "No reminder".to_owned(),
                    0 => "Remind at start".to_owned(),
                    r => format!("{r} min reminder"),
                };
                EventInfo {
                    id: e.id.as_str().into(),
                    title: e.title.as_str().into(),
                    detail: format!("{} · {}", e.start.format("%H:%M"), reminder).into(),
                }
            })
            .collect();
        let days = model(days);
        let weekdays = strings(&weekdays);
        let day_events = model(day_events);
        let msg = self.cal_message.borrow().clone();
        self.each(|ui| {
            let s = ui.global::<State>();
            s.set_month_label(month_label.as_str().into());
            s.set_weekday_labels(weekdays.clone());
            s.set_days(days.clone());
            s.set_selected_label(selected.format("%a, %-d %b").to_string().into());
            s.set_day_events(day_events.clone());
            s.set_today_label(today.format("%-d %B").to_string().into());
            s.set_today_weekday(today.format("%A").to_string().into());
            s.set_calendar_message(msg.as_str().into());
        });
    }

    fn calendar_select(&self, index: i32) {
        let today = Local::now().date_naive();
        let (y, m) = self.cal_view.get();
        let grid = events::month_grid(y, m, platform::week_start(), today, &[]);
        if let Some(cell) = grid.get(index.max(0) as usize) {
            self.cal_selected.set(cell.date);
            if !cell.in_month {
                self.cal_view.set((cell.date.year(), cell.date.month()));
            }
            self.cal_message.borrow_mut().clear();
            self.push_calendar();
        }
    }

    fn event_add(&self, title: &str, time: &str, reminder: i32) {
        let minutes = REMINDER_MINUTES.get(reminder.max(0) as usize).copied().unwrap_or(-1);
        let result = self.cal.borrow_mut().add(self.cal_selected.get(), title, time, minutes);
        *self.cal_message.borrow_mut() = result.err().unwrap_or_default();
        self.push_calendar();
    }

    fn push_outputs(&self) {
        let items: Vec<DeviceInfo> = self
            .outputs
            .borrow()
            .iter()
            .map(|d| {
                let lower = d.name.to_lowercase();
                let glyph = if lower.contains("hdmi") || lower.contains("displayport") || lower.contains("monitor") {
                    '\u{E7F4}'
                } else if ["headphone", "headset", "buds", "airpods", "bluetooth", "hands-free"].iter().any(|k| lower.contains(k)) {
                    '\u{E7F6}'
                } else {
                    '\u{E7F5}'
                };
                DeviceInfo { id: d.id.as_str().into(), name: d.name.as_str().into(), glyph: glyph.to_string().into(), current: d.default }
            })
            .collect();
        let items = model(items);
        self.each(|ui| ui.global::<State>().set_outputs(items.clone()));
    }

    fn push_wallpaper(&self) {
        let w = self.wallpaper.borrow();
        let (has, img) = match &w.1 {
            Some(i) => (true, i.clone()),
            None => (false, Image::default()),
        };
        self.each(|ui| {
            let t = ui.global::<Theme>();
            t.set_has_wallpaper(has);
            t.set_wallpaper(img.clone());
        });
    }

    fn push_tray(&self) {
        if let Some(tray) = self.tray.borrow().as_ref() {
            tray.set_autostart_on(platform::autostart() == AutostartState::On);
        }
    }

    fn flash(self: &Rc<Self>, kind: &str, text: &str, critical: bool, ms: u64) {
        let (kind, text): (SharedString, SharedString) = (kind.into(), text.into());
        self.each(|ui| {
            let s = ui.global::<State>();
            s.set_flash_text(text.clone());
            s.set_flash_critical(critical);
            s.set_flash_kind(kind.clone());
        });
        let weak = Rc::downgrade(self);
        self.flash_timer.start(TimerMode::SingleShot, Duration::from_millis(ms), move || {
            if let Some(app) = weak.upgrade() {
                app.each(|ui| ui.global::<State>().set_flash_kind("".into()));
            }
        });
    }

    fn load_photo(self: &Rc<Self>) {
        let o = self.opts.borrow().photo.clone();
        let tag = {
            let mut p = self.photo.borrow_mut();
            p.generation += 1;
            p.loaded_path = format!("{}|{}|{}", o.source, o.path, o.github);
            p.folder.clear();
            p.title.clear();
            p.subtitle.clear();
            p.image = None;
            format!("photo:{}", p.generation)
        };
        if o.source == "github" {
            if !o.github.is_empty() {
                self.load_github(&o.github, false);
            }
        } else if !o.path.trim().is_empty() {
            let path = PathBuf::from(o.path.trim());
            if path.is_dir() {
                let list = platform::images_in(&path);
                if let Some(first) = list.first().cloned() {
                    platform::load_image_async(tag, first, 256, false);
                }
                self.photo.borrow_mut().folder = list;
            } else if path.is_file() {
                platform::load_image_async(tag, path, 256, false);
            }
        }
        self.push_photo();
    }

    fn next_slide(&self) {
        let (path, tag) = {
            let mut p = self.photo.borrow_mut();
            if p.folder.len() < 2 {
                return;
            }
            p.index = (p.index + 1) % p.folder.len();
            p.generation += 1;
            (p.folder[p.index].clone(), format!("photo:{}", p.generation))
        };
        platform::load_image_async(tag, path, 256, false);
    }

    fn photo_clicked(self: &Rc<Self>) {
        let o = self.opts.borrow().photo.clone();
        if o.source == "github" {
            if !o.github.is_empty() {
                platform::open(&format!("https://github.com/{}", o.github));
            }
        } else if self.photo.borrow().folder.len() > 1 {
            self.next_slide();
        } else if self.photo.borrow().image.is_none() {
            self.pick_photo(false);
        }
    }

    fn pick_photo(self: &Rc<Self>, folder: bool) {
        let owner = self.islands.borrow().first().map(|i| i.hwnd.get()).unwrap_or(0);
        let weak = Rc::downgrade(self);
        Timer::single_shot(Duration::ZERO, move || {
            let picked = if folder { platform::pick_folder(owner) } else { platform::pick_image(owner) };
            if let (Some(path), Some(app)) = (picked, weak.upgrade()) {
                app.set_value("photo.source", json!("local"));
                app.set_value("photo.path", json!(path.display().to_string()));
            }
        });
    }

    fn github_cache(user: &str) -> (PathBuf, PathBuf) {
        let dir = config::cache_dir().join("github");
        (dir.join(format!("{user}.json")), dir.join(format!("{user}.img")))
    }

    fn load_github(self: &Rc<Self>, user: &str, force: bool) {
        let (json_path, img_path) = Self::github_cache(user);
        let fresh = std::fs::metadata(&json_path)
            .and_then(|m| m.modified())
            .ok()
            .and_then(|t| SystemTime::now().duration_since(t).ok())
            .is_some_and(|age| age < GITHUB_REFRESH);
        if let Ok(text) = std::fs::read_to_string(&json_path) {
            self.apply_github_json(user, text.as_bytes());
            if img_path.is_file() {
                let tag = format!("photo:{}", self.photo.borrow().generation);
                platform::load_image_async(tag, img_path.clone(), 256, false);
            }
        }
        if force || !fresh {
            self.photo.borrow_mut().github_fetched = Some((user.to_owned(), Instant::now()));
            platform::http_get(format!("gh-user:{user}"), format!("https://api.github.com/users/{user}"));
        } else {
            self.photo.borrow_mut().github_fetched = Some((user.to_owned(), Instant::now()));
        }
    }

    fn apply_github_json(&self, user: &str, body: &[u8]) -> Option<String> {
        let v: Value = serde_json::from_slice(body).ok()?;
        let name = v["name"].as_str().filter(|s| !s.is_empty()).unwrap_or(user).to_owned();
        let followers = v["followers"].as_i64().unwrap_or(0);
                let mut p = self.photo.borrow_mut();
        p.title = name;
        p.subtitle = format!("{} followers", compact(followers));
        drop(p);
        self.push_photo();
        v["avatar_url"].as_str().map(str::to_owned)
    }

    fn set_lyrics_wanted(&self, on: bool) {
        self.lyrics.borrow_mut().wanted = on;
        if on {
            self.fetch_lyrics_if_needed();
        }
    }

    fn fetch_lyrics_if_needed(&self) {
        let Some(m) = self.media.borrow().clone() else { return };
        if m.title.is_empty() {
            return;
        }
        let key = format!("{}\u{1f}{}", m.title, m.artist);
        let mut l = self.lyrics.borrow_mut();
        if !l.wanted || (l.key == key && l.status != "error") {
            return;
        }
        l.key = key.clone();
        l.lyrics = None;
        l.status = "loading".into();
        drop(l);
        self.push_lyrics();
        platform::http_get(format!("lyrics:{key}"), lyrics::request_url(&m.title, &m.artist, &m.album, m.length));
    }

    fn load_wallpaper(&self) {
        let o = self.opts.borrow();
        let custom = o.appearance.wallpaper_path.trim().trim_start_matches("file://").to_owned();
        let path = if custom.is_empty() { platform::wallpaper_path() } else { Some(PathBuf::from(custom)) };
        let key = path.as_ref().map(|p| p.display().to_string()).unwrap_or_default();
        if !o.appearance.glass {
            return;
        }
        if self.wallpaper.borrow().0 == key {
            return;
        }
        self.wallpaper.borrow_mut().0 = key;
        match path {
            Some(p) => platform::load_image_async("wallpaper".into(), p, 480, true),
            None => {
                self.wallpaper.borrow_mut().1 = None;
                self.push_wallpaper();
            }
        }
    }

    fn tick(self: &Rc<Self>) {
        let lap = self.timer.borrow_mut().tick(Instant::now());
        if self.timer.borrow().running() {
            self.push_timer();
        }
        if let Some(lap) = lap {
            let text = match lap {
                Lap::Focus => "Focus lap done",
                Lap::Break => "Break over",
            };
            self.flash("lap", text, false, 4000);
        }
        let playing = self.media.borrow().as_ref().is_some_and(|m| m.playing);
        if playing && (self.any_expanded() || self.opts.borrow().appearance.activity_line) {
            self.push_media_position();
            if self.lyrics.borrow().wanted {
                self.push_lyrics_index();
            }
        }
        let changed = {
            let mut cfg = self.cfg.borrow_mut();
            cfg.changed_on_disk() && cfg.reload()
        };
        if changed {
            self.apply_config();
        }
        let o = self.opts.borrow().photo.clone();
        if o.source == "local" && o.slideshow_seconds > 0 {
            let secs = Local::now().timestamp();
            if secs % o.slideshow_seconds == 0 {
                self.next_slide();
            }
        }
        if o.source == "github" && !o.github.is_empty() {
            let due = self.photo.borrow().github_fetched.as_ref().is_none_or(|(u, t)| *u != o.github || t.elapsed() >= GITHUB_REFRESH);
            if due {
                self.load_github(&o.github, true);
            }
        }
    }

    fn poll_stats(self: &Rc<Self>) {
        let st = platform::stats();
        self.stats.set(st);
        if self.any_expanded() {
            self.push_stats();
        } else {
            self.each(|ui| {
                let s = ui.global::<State>();
                s.set_battery_available(st.battery.is_some());
                s.set_battery(st.battery.unwrap_or(1.0));
                s.set_charging(st.charging);
            });
        }
        let Some(level) = st.battery else { return };
        let (show_charging, show_low, low_at, critical_at) = {
            let o = self.opts.borrow();
            (o.activities.charging, o.activities.battery, o.battery.low, o.battery.critical)
        };
        let was = self.was_charging.replace(Some(st.charging));
        if st.charging && was == Some(false) && self.armed.get() && show_charging {
            self.flash("charging", "Charging", false, 3200);
        }
        let pct = (level * 100.0).round() as i64;
        let low = !st.charging && pct <= low_at;
        if low && !self.was_low.get() && show_low {
            let critical = pct <= critical_at;
            self.flash("battery", if critical { "Battery critically low" } else { "Low battery" }, critical, 8000);
        }
        self.was_low.set(low);
    }

    fn check_reminders(self: &Rc<Self>) {
        let due = self.cal.borrow_mut().due(Local::now().naive_local());
        if let Some(e) = due.first() {
            if self.opts.borrow().activities.calendar {
                self.flash("reminder", &format!("{} · {}", e.title, e.start.format("%H:%M")), false, 8000);
            }
            self.push_calendar();
        }
    }

    pub fn handle(self: &Rc<Self>, event: Event) {
        match event {
            Event::Media(state) => {
                let old_key = self.media.borrow().as_ref().map(|m| (m.title.clone(), m.artist.clone()));
                *self.media.borrow_mut() = state;
                self.media_at.set(Instant::now());
                self.push_media();
                let new_key = self.media.borrow().as_ref().map(|m| (m.title.clone(), m.artist.clone()));
                if old_key != new_key {
                    let weak = Rc::downgrade(self);
                    Timer::single_shot(Duration::from_millis(400), move || {
                        if let Some(app) = weak.upgrade() {
                            app.fetch_lyrics_if_needed();
                        }
                    });
                }
            }
            Event::MediaArt(px) => {
                *self.art.borrow_mut() = px.as_ref().map(image_of);
                self.push_media();
            }
            Event::Volume { level, muted } => {
                let old = self.volume.replace((level, muted, true));
                self.push_volume();
                let changed = (old.0 - level).abs() > 0.004 || old.1 != muted;
                if changed && self.armed.get() && self.opts.borrow().activities.volume && !self.any_expanded() {
                    self.flash("volume", "", false, 1500);
                }
            }
            Event::Mic { muted } => {
                self.mic.set((muted, true));
                self.push_controls();
            }
            Event::AudioDevices(list) => {
                *self.outputs.borrow_mut() = list;
                self.push_outputs();
            }
            Event::Radios { wifi, bluetooth } => {
                self.radios.set((wifi, bluetooth));
                self.push_controls();
            }
            Event::Brightness(level) => {
                self.brightness.set(level);
                self.push_controls();
            }
            Event::Fullscreen { monitor, active } => {
                if active {
                    self.fullscreen.borrow_mut().insert(monitor.clone());
                } else {
                    self.fullscreen.borrow_mut().remove(&monitor);
                }
                let isle = self.islands.borrow().iter().find(|i| i.monitor.borrow().name == monitor).cloned();
                if let Some(isle) = isle {
                    self.place(&isle);
                }
            }
            Event::DisplayChanged => {
                let weak = Rc::downgrade(self);
                self.place_debounce.start(TimerMode::SingleShot, Duration::from_millis(300), move || {
                    if let Some(app) = weak.upgrade() {
                        app.place_all();
                        app.push_settings();
                    }
                });
            }
            Event::WallpaperChanged => {
                self.wallpaper.borrow_mut().0.clear();
                self.load_wallpaper();
            }
            Event::Foreground => {
                for isle in self.islands.borrow().iter() {
                    if !isle.hidden.get() && isle.hwnd.get() != 0 {
                        platform::keep_on_top(isle.hwnd.get());
                    }
                }
            }
            Event::Command(cmd) => self.command(&cmd),
            Event::SessionEnding => self.quit(),
            Event::Http { tag, result } => self.http_result(&tag, result),
            Event::Image { tag, pixels } => {
                if let Some(generation) = tag.strip_prefix("photo:") {
                    let current = self.photo.borrow().generation.to_string();
                    if generation == current {
                        self.photo.borrow_mut().image = pixels.as_ref().map(image_of);
                        self.push_photo();
                    }
                } else if tag == "wallpaper" {
                    self.wallpaper.borrow_mut().1 = pixels.as_ref().map(image_of);
                    self.push_wallpaper();
                } else if let Some(path) = tag.strip_prefix("thumb:")
                    && let Some(px) = pixels {
                        self.thumbs.borrow_mut().insert(PathBuf::from(path), image_of(&px));
                        self.push_shelf();
                    }
            }
        }
    }

    fn http_result(self: &Rc<Self>, tag: &str, result: Result<Vec<u8>, String>) {
        if let Some(key) = tag.strip_prefix("lyrics:") {
            let mut l = self.lyrics.borrow_mut();
            if l.key != key {
                return;
            }
            match result {
                Ok(body) => {
                    let parsed = lyrics::parse_response(&String::from_utf8_lossy(&body));
                    l.status = match &parsed {
                        Lyrics::Synced(_) => "ready",
                        Lyrics::Plain(_) => "plain",
                        Lyrics::Missing => "missing",
                    }
                    .into();
                    l.lyrics = Some(parsed);
                }
                Err(err) => l.status = if err.contains("404") { "missing" } else { "error" }.into(),
            }
            drop(l);
            self.push_lyrics();
        } else if let Some(user) = tag.strip_prefix("gh-user:") {
            if self.opts.borrow().photo.github != user {
                return;
            }
            let Ok(body) = result else { return };
            let (json_path, _) = Self::github_cache(user);
            let _ = config::write_atomic(&json_path, &body);
            if let Some(avatar) = self.apply_github_json(user, &body)
                && avatar.starts_with("https://avatars.githubusercontent.com/") {
                    let sep = if avatar.contains('?') { '&' } else { '?' };
                    platform::http_get(format!("gh-avatar:{user}"), format!("{avatar}{sep}s=256"));
                }
        } else if let Some(user) = tag.strip_prefix("gh-avatar:") {
            if self.opts.borrow().photo.github != user {
                return;
            }
            if let Ok(body) = result {
                let (_, img_path) = Self::github_cache(user);
                let _ = config::write_atomic(&img_path, &body);
                let mut p = self.photo.borrow_mut();
                p.generation += 1;
                p.image = platform::decode_image(&body, 256).as_ref().map(image_of);
                drop(p);
                self.push_photo();
            }
        }
    }

    pub fn command(self: &Rc<Self>, cmd: &str) {
        let (verb, arg) = cmd.trim().split_once(' ').unwrap_or((cmd.trim(), ""));
        match verb {
            "open" => self.open_tab(arg.trim()),
            "toggle" => {
                let isle = self.island_under_cursor();
                if let Some(isle) = isle {
                    if isle.ui.get_expanded() {
                        isle.ui.invoke_close_panel();
                    } else {
                        isle.ui.invoke_open_tab("".into());
                    }
                }
            }
            "quit" => self.quit(),
            _ => self.open_tab(""),
        }
    }

    fn island_under_cursor(&self) -> Option<Rc<Isle>> {
        let islands = self.islands.borrow();
        islands.iter().find(|i| i.monitor.borrow().primary).or(islands.first()).cloned()
    }

    pub fn open_tab(&self, tab: &str) {
        let known = self.opts.borrow().shown_tabs();
        let tab = if known.iter().any(|t| t == tab) { tab } else { "" };
        if let Some(isle) = self.island_under_cursor() {
            isle.ui.invoke_open_tab(tab.into());
        }
    }

    fn make_tray(self: &Rc<Self>) {
        let tray = match Tray::new() {
            Ok(t) => t,
            Err(err) => {
                log::warn!("tray icon unavailable: {err}");
                return;
            }
        };
        tray.set_tray_image(tray_icon());
        let w = Rc::downgrade(self);
        let w2 = w.clone();
        tray.on_open_notch(move || {
            if let Some(app) = w2.upgrade() {
                app.open_tab("");
            }
        });
        let w2 = w.clone();
        tray.on_open_settings(move || {
            if let Some(app) = w2.upgrade() {
                app.open_tab("settings");
            }
        });
        let w2 = w.clone();
        tray.on_open_config(move || {
            if let Some(app) = w2.upgrade() {
                platform::open_path(app.cfg.borrow().path());
            }
        });
        let w2 = w.clone();
        tray.on_toggle_autostart(move || {
            if let Some(app) = w2.upgrade() {
                let on = platform::autostart() != AutostartState::On;
                app.set_autostart(on);
            }
        });
        tray.on_quit(move || {
            if let Some(app) = w.upgrade() {
                app.quit();
            }
        });
        let _ = tray.show();
        *self.tray.borrow_mut() = Some(tray);
    }

    pub fn quit(&self) {
        self.notes.borrow_mut().flush();
        platform::shutdown();
        let _ = slint::quit_event_loop();
    }
}

fn tray_icon() -> Image {
    let (w, h) = (32u32, 32u32);
    let mut px = vec![0u8; (w * h * 4) as usize];
    let (x0, y0, x1, y1, r) = (2.0f32, 10.0f32, 30.0f32, 22.0f32, 6.0f32);
    for y in 0..h {
        for x in 0..w {
            let (fx, fy) = (x as f32 + 0.5, y as f32 + 0.5);
            let cx = fx.clamp(x0 + r, x1 - r);
            let cy = fy.clamp(y0 + r, y1 - r);
            let d = ((fx - cx).powi(2) + (fy - cy).powi(2)).sqrt();
            let coverage = (r + 0.5 - d).clamp(0.0, 1.0);
            if coverage > 0.0 {
                let rim = (d - (r - 1.2)).clamp(0.0, 1.0);
                let c = (90.0 * rim) as u8;
                let i = ((y * w + x) * 4) as usize;
                px[i] = c;
                px[i + 1] = c;
                px[i + 2] = c.saturating_add((4.0 * rim) as u8);
                px[i + 3] = (coverage * 255.0) as u8;
            }
        }
    }
    Image::from_rgba8(SharedPixelBuffer::clone_from_slice(&px, w, h))
}

fn native_handle(ui: &Island) -> Option<isize> {
    use slint::winit_030::winit::raw_window_handle::{HasWindowHandle, RawWindowHandle};
    use slint::winit_030::WinitWindowAccessor;
    ui.window().with_winit_window(|w| match w.window_handle().ok()?.as_raw() {
        RawWindowHandle::Win32(h) => Some(h.hwnd.get()),
        _ => None,
    })?
}

fn compact(n: i64) -> String {
    match n {
        n if n >= 1_000_000 => format!("{:.1}M", n as f64 / 1e6).replace(".0M", "M"),
        n if n >= 1_000 => format!("{:.1}k", n as f64 / 1e3).replace(".0k", "k"),
        n => n.to_string(),
    }
}

fn contains(outer: &Rect, inner: &Rect) -> bool {
    inner.w <= 0
        || (inner.x >= outer.x && inner.y >= outer.y && inner.x + inner.w <= outer.x + outer.w && inner.y + inner.h <= outer.y + outer.h)
}

fn inflate(r: Rect, by: i32) -> Rect {
    if r.w <= 0 {
        return r;
    }
    let x = (r.x - by).max(0);
    let y = (r.y - by).max(0);
    Rect { x, y, w: r.x + r.w + by - x, h: r.y + r.h + by - y }
}

fn exact_region(isle: &Isle) -> (Rect, i32, Rect, i32) {
    let r = isle.ui.get_region();
    let s = isle.ui.window().scale_factor();
    let px = |v: i32| (v as f32 * s).round() as i32;
    let body = Rect { x: px(r.x), y: px(r.y), w: px(r.w), h: px(r.h) };
    let strip = if r.sw > 0 { Rect { x: px(r.sx), y: px(r.sy), w: px(r.sw), h: px(r.sh) } } else { Rect::default() };
    (body, px(r.r), strip, px(r.sr))
}

fn apply_region(isle: &Isle, body: Rect, body_r: i32, strip: Rect, strip_r: i32) {
    let mut rects = vec![(body, body_r)];
    if strip.w > 0 {
        rects.push((strip, strip_r));
    }
    platform::set_input_region(isle.hwnd.get(), &rects);
    isle.applied.set(Some((body, strip)));
}

fn update_region(isle: &Rc<Isle>) {
    if isle.hwnd.get() == 0 {
        return;
    }
    let (body, body_r, strip, strip_r) = exact_region(isle);
    let fits = isle.applied.get().is_some_and(|(b, st)| contains(&b, &body) && contains(&st, &strip));
    if !fits {
        let margin = (48.0 * isle.ui.window().scale_factor()).round() as i32;
        apply_region(isle, inflate(body, margin), body_r + margin, inflate(strip, margin), strip_r + margin);
    }
    let weak = Rc::downgrade(isle);
    isle.settle.start(TimerMode::SingleShot, Duration::from_millis(120), move || {
        if let Some(isle) = weak.upgrade()
            && isle.hwnd.get() != 0 {
                let (body, body_r, strip, strip_r) = exact_region(&isle);
                apply_region(&isle, body, body_r, strip, strip_r);
            }
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn region_grows_in_steps() {
        let a = Rect { x: 10, y: 0, w: 100, h: 34 };
        let big = inflate(a, 48);
        assert_eq!(big, Rect { x: 0, y: 0, w: 158, h: 82 });
        assert!(contains(&big, &Rect { x: 20, y: 0, w: 120, h: 60 }));
        assert!(!contains(&big, &Rect { x: 0, y: 0, w: 200, h: 34 }));
        assert!(contains(&big, &Rect::default()), "a hidden strip always fits");
    }

    #[test]
    fn compact_numbers() {
        assert_eq!(compact(950), "950");
        assert_eq!(compact(12_000), "12k");
        assert_eq!(compact(1_260), "1.3k");
        assert_eq!(compact(2_000_000), "2M");
    }

    #[test]
    fn url_detection() {
        assert!(is_url("https://example.org"));
        assert!(is_url("ms-settings:"));
        assert!(is_url("mailto:me@example.org"));
        assert!(!is_url("C:\\Windows\\notepad.exe"));
        assert!(!is_url("explorer \"%USERPROFILE%\""));
        assert!(!is_url("wt"));
        assert!(!is_url("cmd /c echo a:b"));
    }

    #[test]
    fn colors_parse_with_fallback() {
        let fb = slint::Color::from_rgb_u8(1, 2, 3);
        assert_eq!(parse_color("#0a84ff", fb), slint::Color::from_rgb_u8(0x0a, 0x84, 0xff));
        assert_eq!(parse_color("nope", fb), fb);
        assert_eq!(parse_color("#ff000080", fb), slint::Color::from_argb_u8(0x80, 0xff, 0, 0));
        assert_eq!(parse_color("#f00", fb), slint::Color::from_rgb_u8(0xff, 0, 0));
        assert_eq!(parse_color("#aé123", fb), fb, "non-ASCII must not panic");
    }
}
