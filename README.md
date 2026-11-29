# Notchy

A little dynamic island for your desktop. It floats at the top of every monitor, shows what's
going on in a black pill, and opens into a glass panel when you hover it. It sits above any
bar and doesn't take up space.

![Notchy open on the Nook tab](docs/screenshots/nook.png)

There are two versions. The Linux one runs on [Quickshell](https://quickshell.org) and has
everything. The Windows one is a separate, native app. Both read the same kind
of settings file, and you can change almost everything from the Settings tab inside the notch.

I use it every day and keep adding things, so expect updates.

| | |
|---|---|
| ![Closed pill](docs/screenshots/closed.png) | ![Music](docs/screenshots/music.png) |
| ![Calendar](docs/screenshots/calendar.png) | ![Settings](docs/screenshots/settings.png) |

## What it does

| | Linux | Windows |
|---|:-:|:-:|
| Now playing with cover and controls, swipe sideways to skip | yes | yes |
| Music tab: seek, shuffle, switch the audio output, synced lyrics | yes | yes |
| Quick controls: volume, brightness, mic mute, Wi-Fi, Bluetooth | | yes |
| Volume pop-up, charger plugged in, low battery | yes | yes |
| Focus timer (pomodoro) | yes | yes |
| Shortcuts: up to eight buttons for apps, folders or sites | 4 | 8 |
| To-dos and a scratch note | yes | yes |
| Calendar with reminders | yes | yes |
| Files tray: drop files on the notch, drag them out again | yes | yes |
| Your photo, a photo slideshow, or a GitHub profile card | | yes |
| CPU, memory and battery at a glance | yes | yes |
| Drag it sideways to move it (snaps left, centre or right), drag up to tuck it away | yes | yes |
| One notch per monitor, including ones you plug in later | yes | yes |
| Keeps the top of the screen free, so maximized windows start below it | | yes |
| Start with the computer | | yes |
| Brightness, Bluetooth, Wi-Fi and VPN pop-ups | yes | |
| Download progress for `~/Downloads` | yes | |
| `notch-run` shows any long command live in the notch | yes | |
| Mic, camera and screen-share dots, screen recording timer | yes | |
| Notifications and lyrics in the pill (both off until you turn them on) | yes | |
| Hides while a window is fullscreen | Hyprland | yes |

## Linux

You need Quickshell 0.2 or newer, the Material Symbols Rounded font, and a Wayland compositor
with layer-shell (Hyprland, Sway, river, niri, KDE and others work).

Some features use extra tools if you have them: `nmcli` for Wi-Fi and VPN, `gio` and `stdbuf`
for downloads, `wl-clipboard` for Ctrl+V to the tray, `kdeconnect-cli` for sending to your
phone, `wf-recorder` for the recording timer, and `python3` for fullscreen detection on Hyprland.

```sh
git clone https://github.com/hessoruby/notchy.git
cd notchy
./install.sh
qs -c notchy
```

`install.sh` links the folder as `~/.config/quickshell/notchy` and puts `notch-run` in
`~/.local/bin`. You can also skip it and run `qs -p /path/to/notchy`.

To start it with Hyprland, add `exec-once = qs -c notchy`. Shortcuts:

```
bind  = SUPER, N, global, notchy:toggle
bindn = CTRL, V, global, notchy:paste
```

The second one parks whatever you copied in the tray when the pointer is on the notch, and
normal paste still works everywhere else.

From a script: `qs -c notchy ipc call notchy toggle`, or `ipc call notchy open settings`.

`notch-run -l "Build" make -j8` shows the command in the notch while it runs, then a tick or
a cross.

## Windows

Get `Notchy-Setup.exe` from [Releases](../../releases) and run it. It installs for your user
only (no admin rights) and starts with Windows unless you untick that. There is also a plain
`Notchy.exe` if you'd rather not install anything.

Notchy reserves a thin strip at the top of each screen, the way the taskbar does, so maximized
windows start below the notch instead of under it. You can turn that off in Settings, System.
It hides while a game, video or presentation is fullscreen.

It sits in the system tray, where right-click gives you Settings, Start with Windows and Quit.
Running it a second time talks to the copy that's already open, so these work as hotkeys:

```
Notchy.exe --toggle
Notchy.exe --open settings
Notchy.exe --quit
```

Windows may warn that the app is from an unknown publisher, because it isn't code-signed.
Click "More info", then "Run anyway".

The Windows app is written in Rust with [Slint](https://slint.dev). To build it yourself:

```sh
cd windows-rs
cargo build --release      # on Windows: target\release\notchy.exe
cargo test
```

## Settings

Use the Settings tab, or edit the file. Changes show up straight away.

- Linux: `~/.config/notchy/config.json`
- Windows: `%APPDATA%\notchy\config.json`

Notchy fills in anything missing with the default, so the file always lists every option:

```jsonc
{
  "position":   { "anchor": "center", "offsetY": 3, "screens": [], "tucked": false },
  "appearance": { "pillHeight": 34, "pillRadius": 17, "background": "#000000",
                  "accent": "#0a84ff", "glass": true, "wallpaperPath": "" },
  "behavior":   { "openOnHover": true, "hoverOpenDelay": 160, "closeDelay": 380 },
  "tabs":       ["nook", "music", "calendar", "tray", "notes", "mirror", "settings"],
  "links":      [{ "name": "Files", "icon": "folder", "command": "xdg-open \"$HOME\"" },
                 { "name": "Web", "icon": "public", "url": "https://duckduckgo.com" }]
}
```

An empty `screens` list means every monitor. If you have a bar, raise `offsetY` so the notch
sits under it. Icon names come from [Material Symbols](https://fonts.google.com/icons).

The glass shows a blurred copy of your wallpaper. Put your wallpaper's path in
`wallpaperPath`, or leave it empty if you use swww or hyprpaper and Notchy finds it. Without
a wallpaper the panel is plain black.

## Privacy

Everything stays on your computer. Notes, to-dos, events and the tray are saved in your home
folder and only your user can read them. Notchy only goes online for two things you turn on
yourself: lyrics (the song's title, artist, album and length go to [lrclib.net](https://lrclib.net))
and, on Windows, the GitHub card (your chosen user name goes to api.github.com, at most once an
hour, without signing in). Notification images are only loaded from your computer, never from
the internet. Shortcut commands run exactly as you wrote them in your config.

## Credits

The Linux version grew out of the dynamic island I built in my
[end-4/dots-hyprland](https://github.com/end-4/dots-hyprland) setup (GPL-3.0), and some of its
services (media, notifications, CPU and memory) come from there. Icons are Material Symbols by
Google (Apache-2.0) on Linux and Segoe Fluent Icons (part of Windows) on Windows.

## License

GPL-3.0, see [LICENSE](LICENSE).
