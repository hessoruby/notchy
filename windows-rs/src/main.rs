#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod app;
mod config;
mod events;
mod icons;
mod logging;
mod lyrics;
mod notes;
mod platform;
mod shelf;
mod timer;

slint::include_modules!();

#[derive(Debug, PartialEq)]
enum Launch {
    Run(Option<String>),
    Quit,
    SetAutostart(bool),
}

fn parse_args(args: &[String]) -> Launch {
    let mut it = args.iter().skip(1);
    while let Some(a) = it.next() {
        match a.as_str() {
            "--open" => return Launch::Run(Some(format!("open {}", it.next().map(String::as_str).unwrap_or("")).trim().to_owned())),
            "--toggle" => return Launch::Run(Some("toggle".into())),
            "--quit" => return Launch::Quit,
            "--set-autostart" => return Launch::SetAutostart(it.next().map(String::as_str) != Some("off")),
            _ => {}
        }
    }
    Launch::Run(None)
}

fn main() {
    logging::init();
    let args: Vec<String> = std::env::args().collect();
    let launch = parse_args(&args);

    if let Launch::SetAutostart(on) = launch {
        let mut cfg = config::ConfigFile::open(&config::config_dir());
        cfg.set("windows.startWithWindows", serde_json::json!(on));
        platform::set_autostart(on);
        return;
    }

    if !platform::claim_single_instance() {
        let cmd = match &launch {
            Launch::Quit => "quit".to_owned(),
            Launch::Run(Some(c)) => c.clone(),
            _ => "open".to_owned(),
        };
        if !platform::send_to_running(&cmd) {
            log::warn!("another Notchy holds the lock but didn't answer");
        }
        return;
    }
    if launch == Launch::Quit {
        return;
    }

    let default_hook = std::panic::take_hook();
    std::panic::set_hook(Box::new(move |info| {
        platform::release_all_appbars();
        log::error!("panic: {info}");
        default_hook(info);
    }));

    log::info!("Notchy {} starting", env!("CARGO_PKG_VERSION"));
    platform::init();

    let selected = slint::BackendSelector::new()
        .backend_name("winit".into())
        .renderer_name("femtovg".into())
        .with_winit_window_attributes_hook(|attrs| {
            use slint::winit_030::winit::window::WindowLevel;
            let attrs = attrs
                .with_decorations(false)
                .with_transparent(true)
                .with_resizable(false)
                .with_active(false)
                .with_window_level(WindowLevel::AlwaysOnTop);
            #[cfg(windows)]
            let attrs = {
                use slint::winit_030::winit::platform::windows::WindowAttributesExtWindows;
                attrs.with_skip_taskbar(true).with_undecorated_shadow(false)
            };
            attrs
        })
        .select();
    if let Err(err) = selected {
        log::error!("can't start the UI: {err}");
        return;
    }

    platform::set_sink(app::deliver);
    platform::on_session_end(app::save_now);
    let app = app::App::new();
    app.start();
    if let Launch::Run(Some(cmd)) = &launch {
        let cmd = cmd.clone();
        let app2 = app.clone();
        slint::Timer::single_shot(std::time::Duration::from_millis(600), move || app2.command(&cmd));
    }
    if let Err(err) = slint::run_event_loop_until_quit() {
        log::error!("event loop: {err}");
    }
    platform::shutdown();
    log::info!("Notchy stopped");
}

#[cfg(test)]
mod tests {
    use super::*;

    fn args(a: &[&str]) -> Vec<String> {
        std::iter::once("notchy").chain(a.iter().copied()).map(String::from).collect()
    }

    #[test]
    fn parses_command_line() {
        assert_eq!(parse_args(&args(&[])), Launch::Run(None));
        assert_eq!(parse_args(&args(&["--autostart"])), Launch::Run(None));
        assert_eq!(parse_args(&args(&["--open", "tray"])), Launch::Run(Some("open tray".into())));
        assert_eq!(parse_args(&args(&["--open"])), Launch::Run(Some("open".into())));
        assert_eq!(parse_args(&args(&["--toggle"])), Launch::Run(Some("toggle".into())));
        assert_eq!(parse_args(&args(&["--quit"])), Launch::Quit);
        assert_eq!(parse_args(&args(&["--set-autostart", "off"])), Launch::SetAutostart(false));
        assert_eq!(parse_args(&args(&["--set-autostart", "on"])), Launch::SetAutostart(true));
    }
}
