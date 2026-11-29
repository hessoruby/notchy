use slint::platform::software_renderer::{MinimalSoftwareWindow, PremultipliedRgbaColor, RepaintBufferType};
use slint::platform::{Platform, WindowAdapter};
use slint::{ComponentHandle, Model, ModelRc, SharedString, VecModel};
use std::cell::Cell;
use std::rc::Rc;
use std::time::Duration;

slint::include_modules!();

thread_local! { static NOW: Cell<u64> = const { Cell::new(0) }; }

struct Shot(Rc<MinimalSoftwareWindow>);
impl Platform for Shot {
    fn create_window_adapter(&self) -> Result<Rc<dyn WindowAdapter>, slint::PlatformError> {
        Ok(self.0.clone())
    }
    fn duration_since_start(&self) -> Duration {
        Duration::from_millis(NOW.with(|n| n.get()))
    }
}

fn advance(ms: u64) {
    for _ in 0..(ms / 16) {
        NOW.with(|n| n.set(n.get() + 16));
        slint::platform::update_timers_and_animations();
    }
}

fn save(win: &MinimalSoftwareWindow, w: u32, h: u32, path: &str) {
    win.request_redraw();
    let mut buf = vec![PremultipliedRgbaColor::default(); (w * h) as usize];
    win.draw_if_needed(|r| {
        r.render(&mut buf, w as usize);
    });
    let mut img = image::RgbaImage::new(w, h);
    for (i, p) in buf.iter().enumerate() {
        let a = p.alpha as u32;
        let bg = 70u32;
        let c = |v: u8| ((v as u32) + bg * (255 - a) / 255).min(255) as u8;
        img.put_pixel(i as u32 % w, i as u32 / w, image::Rgba([c(p.red), c(p.green), c(p.blue), 255]));
    }
    img.save(path).expect("save png");
    println!("wrote {path}");
}

fn strings(v: &[&str]) -> ModelRc<SharedString> {
    ModelRc::new(VecModel::from(v.iter().map(|s| SharedString::from(*s)).collect::<Vec<_>>()))
}

fn main() {
    let out = std::env::args().nth(1).unwrap_or_else(|| ".".into());
    let win = MinimalSoftwareWindow::new(RepaintBufferType::NewBuffer);
    slint::platform::set_platform(Box::new(Shot(win.clone()))).unwrap();
    let (w, h) = (1400u32, 420u32);
    let ui = Island::new().unwrap();
    win.set_size(slint::PhysicalSize::new(w, h));
    let s = ui.global::<State>();
    let tabs: Vec<TabInfo> = ["nook", "music", "calendar", "tray", "notes", "timer", "settings"]
        .iter()
        .map(|t| TabInfo { id: (*t).into(), glyph: "\u{E80F}".into(), label: t.to_uppercase().into() })
        .collect();
    s.set_tabs(ModelRc::new(VecModel::from(tabs)));
    s.set_media(MediaInfo {
        has: true,
        title: "I Tried Every Mac Notch App".into(),
        artist: "Yabluko".into(),
        playing: true,
        length: 0.0,
        ..Default::default()
    });
    s.set_volume(0.6);
    s.set_volume_available(true);
    s.set_brightness_available(true);
    s.set_brightness(0.4);
    s.set_mic_available(true);
    s.set_wifi_available(true);
    s.set_wifi_on(true);
    s.set_bt_available(true);
    s.set_cpu(0.26);
    s.set_memory(0.52);
    s.set_battery_available(true);
    s.set_battery(1.0);
    s.set_photo_source("github".into());
    s.set_photo_title("Octo Cat".into());
    s.set_photo_subtitle("12k followers · 8 repos".into());
    let links: Vec<LinkInfo> = ["Files", "Downloads", "Terminal", "Web", "Settings", "Calc"]
        .iter()
        .map(|n| LinkInfo { name: (*n).into(), glyph: "\u{E8B7}".into() })
        .collect();
    s.set_links(ModelRc::new(VecModel::from(links)));
    s.set_todos(ModelRc::new(VecModel::from(vec![
        TodoInfo { content: "Ship Notchy 0.2".into(), done: false },
        TodoInfo { content: "Fix the AppBar".into(), done: true },
    ])));
    s.set_month_label("November".into());
    let days: Vec<DayCell> = (0..42)
        .map(|i| DayCell { day: (i % 30) + 1, in_month: i > 5 && i < 36, today: i == 34, selected: i == 34, has_events: i == 20, weekend: i % 7 >= 5 })
        .collect();
    s.set_days(ModelRc::new(VecModel::from(days)));
    s.set_selected_label("Sun, 29 Nov".into());
    s.set_timer_left(1500);
    s.set_timer_lap(1500);
    s.set_lyrics(strings(&["first line", "second line", "third line"]));
    s.set_link_names(strings(&["Files", "Web"]));
    s.set_link_icons(strings(&["folder", "public"]));
    s.set_link_targets(strings(&["explorer", "https://duckduckgo.com"]));
    let _ = s.get_tabs().row_count();
    ui.show().unwrap();

    advance(1000);
    save(&win, w, h, &format!("{out}/shot-closed.png"));
    for tab in ["nook", "music", "calendar", "tray", "notes", "timer", "settings"] {
        ui.invoke_open_tab(tab.into());
        advance(1200);
        save(&win, w, h, &format!("{out}/shot-{tab}.png"));
    }
    ui.invoke_close_panel();
    s.set_flash_kind("volume".into());
    advance(800);
    save(&win, w, h, &format!("{out}/shot-volume.png"));
}
