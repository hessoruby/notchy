mod appbar;
mod audio;
mod brightness;
mod http;
mod media;
mod radios;
mod shell;

pub use appbar::{release_all_appbars, release_appbars_except, reserve_top};
pub use audio::{set_default_device, set_mic_muted, set_muted, set_volume, start_audio};
pub use brightness::{refresh_brightness, set_brightness, start_brightness};
pub use http::http_get;
pub use media::{media_command, start_media};
pub use radios::{set_radio, start_radios};
pub use shell::{drag_out, pick_folder, pick_image};

use super::{emit, AutostartState, Event, Monitor, Rect, Stats};
use std::os::windows::process::CommandExt;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use windows::core::{w, BOOL, HSTRING, PCWSTR};
use windows::Win32::Foundation::{ERROR_ALREADY_EXISTS, ERROR_SUCCESS, FILETIME, HWND, LPARAM, LRESULT, RECT, WPARAM};
use windows::Win32::Graphics::Dwm::{DwmSetWindowAttribute, DWMWA_WINDOW_CORNER_PREFERENCE, DWMWCP_DONOTROUND};
use windows::Win32::Graphics::Gdi::{
    CombineRgn, CreateRectRgn, CreateRoundRectRgn, DeleteObject, EnumDisplayMonitors, GetMonitorInfoW, HDC,
    HGDIOBJ, HMONITOR, MONITORINFO, MONITORINFOEXW, RGN_OR, SetWindowRgn,
};
use windows::Win32::System::Com::{CoInitializeEx, COINIT_APARTMENTTHREADED, COINIT_MULTITHREADED};
use windows::Win32::System::DataExchange::COPYDATASTRUCT;
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::System::Power::{GetSystemPowerStatus, SYSTEM_POWER_STATUS};
use windows::Win32::System::Registry::{
    RegCloseKey, RegCreateKeyExW, RegDeleteValueW, RegOpenKeyExW, RegQueryValueExW, RegSetValueExW, HKEY,
    HKEY_CURRENT_USER, KEY_QUERY_VALUE, KEY_SET_VALUE, REG_BINARY, REG_OPTION_NON_VOLATILE, REG_SAM_FLAGS, REG_SZ,
};
use windows::Win32::System::SystemInformation::{GlobalMemoryStatusEx, MEMORYSTATUSEX};
use windows::Win32::System::Threading::{CreateMutexW, GetSystemTimes};
use windows::Win32::UI::Accessibility::{SetWinEventHook, HWINEVENTHOOK};
use windows::Win32::UI::HiDpi::{
    GetDpiForMonitor, SetProcessDpiAwarenessContext, DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2, MDT_EFFECTIVE_DPI,
};
use windows::Win32::UI::Shell::ShellExecuteW;
use windows::Win32::UI::WindowsAndMessaging::*;

pub(crate) fn hwnd(h: isize) -> HWND {
    HWND(h as *mut core::ffi::c_void)
}

pub(crate) fn wide(s: &str) -> Vec<u16> {
    s.encode_utf16().chain(std::iter::once(0)).collect()
}

const MESSAGE_CLASS: PCWSTR = w!("NotchyMessageWindow");
const COPYDATA_TAG: usize = 0x4e4f_5443;
const SPI_SETDESKWALLPAPER_ID: usize = 0x0014;
const SPI_SETWORKAREA_ID: usize = 0x002F;

pub fn init() {
    unsafe {
        let _ = SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        let _ = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
    }
    create_message_window();
    unsafe {
        let hook: HWINEVENTHOOK = SetWinEventHook(
            EVENT_SYSTEM_FOREGROUND,
            EVENT_SYSTEM_FOREGROUND,
            None,
            Some(on_foreground),
            0,
            0,
            WINEVENT_OUTOFCONTEXT | WINEVENT_SKIPOWNPROCESS,
        );
        if hook.is_invalid() {
            log::warn!("foreground hook failed; the notch may drop behind other topmost windows");
        }
    }
}

pub fn shutdown() {
    release_all_appbars();
}

pub(crate) fn init_mta() {
    unsafe {
        let _ = CoInitializeEx(None, COINIT_MULTITHREADED);
    }
}

unsafe extern "system" fn on_foreground(
    _hook: HWINEVENTHOOK,
    _event: u32,
    _hwnd: HWND,
    _object: i32,
    _child: i32,
    _thread: u32,
    _time: u32,
) {
    emit(Event::Foreground);
}

fn create_message_window() {
    unsafe {
        let instance = GetModuleHandleW(None).unwrap_or_default();
        let class = WNDCLASSEXW {
            cbSize: std::mem::size_of::<WNDCLASSEXW>() as u32,
            lpfnWndProc: Some(message_proc),
            hInstance: instance.into(),
            lpszClassName: MESSAGE_CLASS,
            ..Default::default()
        };
        RegisterClassExW(&class);
        if let Err(err) = CreateWindowExW(
            WS_EX_TOOLWINDOW,
            MESSAGE_CLASS,
            w!("Notchy"),
            WS_POPUP,
            0,
            0,
            0,
            0,
            None,
            None,
            Some(instance.into()),
            None,
        ) {
            log::error!("message window: {err}");
        }
    }
}

unsafe extern "system" fn message_proc(h: HWND, msg: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    match msg {
        WM_COPYDATA => {
            let data = unsafe { &*(lparam.0 as *const COPYDATASTRUCT) };
            if data.dwData == COPYDATA_TAG && !data.lpData.is_null() && data.cbData <= 1024 {
                let bytes = unsafe { std::slice::from_raw_parts(data.lpData as *const u8, data.cbData as usize) };
                let text: String = String::from_utf8_lossy(bytes).chars().take(200).collect();
                emit(Event::Command(text));
                return LRESULT(1);
            }
            LRESULT(0)
        }
        WM_DISPLAYCHANGE | WM_DPICHANGED => {
            emit(Event::DisplayChanged);
            LRESULT(0)
        }
        WM_SETTINGCHANGE => {
            match wparam.0 {
                SPI_SETDESKWALLPAPER_ID => emit(Event::WallpaperChanged),
                SPI_SETWORKAREA_ID => emit(Event::DisplayChanged),
                _ => {}
            }
            LRESULT(0)
        }
        WM_QUERYENDSESSION => LRESULT(1),
        WM_ENDSESSION => {
            if wparam.0 != 0 {
                crate::platform::session_ending();
                release_all_appbars();
                emit(Event::SessionEnding);
            }
            LRESULT(0)
        }
        _ => unsafe { DefWindowProcW(h, msg, wparam, lparam) },
    }
}

pub fn claim_single_instance() -> bool {
    unsafe {
        match CreateMutexW(None, true, w!("Local\\Notchy.SingleInstance")) {
            Ok(_handle) => windows::Win32::Foundation::GetLastError() != ERROR_ALREADY_EXISTS,
            Err(_) => true,
        }
    }
}

pub fn send_to_running(command: &str) -> bool {
    unsafe {
        let Ok(target) = FindWindowW(MESSAGE_CLASS, PCWSTR::null()) else { return false };
        let bytes = command.as_bytes();
        let data = COPYDATASTRUCT { dwData: COPYDATA_TAG, cbData: bytes.len() as u32, lpData: bytes.as_ptr() as *mut _ };
        let mut result = 0usize;
        let ok = SendMessageTimeoutW(
            target,
            WM_COPYDATA,
            WPARAM(0),
            LPARAM(&data as *const _ as isize),
            SMTO_ABORTIFHUNG | SMTO_BLOCK,
            2000,
            Some(&mut result),
        );
        ok.0 != 0 && result == 1
    }
}

pub fn monitors() -> Vec<Monitor> {
    unsafe extern "system" fn collect(m: HMONITOR, _dc: HDC, _r: *mut RECT, data: LPARAM) -> BOOL {
        let list = unsafe { &mut *(data.0 as *mut Vec<HMONITOR>) };
        list.push(m);
        BOOL(1)
    }
    let mut handles: Vec<HMONITOR> = Vec::new();
    unsafe {
        let _ = EnumDisplayMonitors(None, None, Some(collect), LPARAM(&mut handles as *mut _ as isize));
    }
    let mut out = Vec::new();
    for m in handles {
        let mut info = MONITORINFOEXW::default();
        info.monitorInfo.cbSize = std::mem::size_of::<MONITORINFOEXW>() as u32;
        if !unsafe { GetMonitorInfoW(m, &mut info as *mut MONITORINFOEXW as *mut MONITORINFO) }.as_bool() {
            continue;
        }
        let (mut dx, mut dy) = (96u32, 96u32);
        let _ = unsafe { GetDpiForMonitor(m, MDT_EFFECTIVE_DPI, &mut dx, &mut dy) };
        let r = info.monitorInfo.rcMonitor;
        let name_len = info.szDevice.iter().position(|&c| c == 0).unwrap_or(info.szDevice.len());
        out.push(Monitor {
            name: String::from_utf16_lossy(&info.szDevice[..name_len]),
            rect: Rect { x: r.left, y: r.top, w: r.right - r.left, h: r.bottom - r.top },
            scale: dx as f32 / 96.0,
            primary: info.monitorInfo.dwFlags & 1 != 0,
        });
    }
    out
}

pub fn setup_island_window(h: isize) {
    let h = hwnd(h);
    unsafe {
        let ex = GetWindowLongPtrW(h, GWL_EXSTYLE) as u32;
        let ex = (ex | WS_EX_TOOLWINDOW.0 | WS_EX_NOACTIVATE.0 | WS_EX_TOPMOST.0) & !WS_EX_APPWINDOW.0;
        SetWindowLongPtrW(h, GWL_EXSTYLE, ex as isize);
        let pref = DWMWCP_DONOTROUND;
        let _ = DwmSetWindowAttribute(
            h,
            DWMWA_WINDOW_CORNER_PREFERENCE,
            &pref as *const _ as *const core::ffi::c_void,
            std::mem::size_of_val(&pref) as u32,
        );
        let _ = SetWindowPos(h, Some(HWND_TOPMOST), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_FRAMECHANGED);
    }
}

pub fn set_input_region(h: isize, rects: &[(Rect, i32)]) {
    unsafe {
        let region = CreateRectRgn(0, 0, 0, 0);
        for (r, radius) in rects {
            if r.w <= 0 || r.h <= 0 {
                continue;
            }
            let d = (radius * 2).max(0);
            let part = CreateRoundRectRgn(r.x, r.y, r.x + r.w + 1, r.y + r.h + 1, d, d);
            CombineRgn(Some(region), Some(region), Some(part), RGN_OR);
            let _ = DeleteObject(HGDIOBJ(part.0));
        }
        if SetWindowRgn(hwnd(h), Some(region), true) == 0 {
            let _ = DeleteObject(HGDIOBJ(region.0));
        }
    }
}

pub fn keep_on_top(h: isize) {
    unsafe {
        let _ = SetWindowPos(
            hwnd(h),
            Some(HWND_TOPMOST),
            0,
            0,
            0,
            0,
            SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOOWNERZORDER,
        );
    }
}

pub fn activate_window(h: isize) {
    unsafe {
        let _ = SetForegroundWindow(hwnd(h));
    }
}

static LAST_TIMES: Mutex<Option<(u64, u64)>> = Mutex::new(None);

fn ft(t: FILETIME) -> u64 {
    ((t.dwHighDateTime as u64) << 32) | t.dwLowDateTime as u64
}

pub fn stats() -> Stats {
    let mut out = Stats::default();
    unsafe {
        let (mut idle, mut kernel, mut user) = (FILETIME::default(), FILETIME::default(), FILETIME::default());
        if GetSystemTimes(Some(&mut idle), Some(&mut kernel), Some(&mut user)).is_ok() {
            let total = ft(kernel) + ft(user);
            let idle = ft(idle);
            let mut last = LAST_TIMES.lock().unwrap_or_else(|e| e.into_inner());
            if let Some((li, lt)) = *last {
                let dt = total.saturating_sub(lt);
                if dt > 0 {
                    out.cpu = (1.0 - idle.saturating_sub(li) as f64 / dt as f64).clamp(0.0, 1.0) as f32;
                }
            }
            *last = Some((idle, total));
        }
        let mut mem = MEMORYSTATUSEX { dwLength: std::mem::size_of::<MEMORYSTATUSEX>() as u32, ..Default::default() };
        if GlobalMemoryStatusEx(&mut mem).is_ok() {
            out.memory = mem.dwMemoryLoad as f32 / 100.0;
        }
        let mut power = SYSTEM_POWER_STATUS::default();
        if GetSystemPowerStatus(&mut power).is_ok() {
            let no_battery = power.BatteryFlag == 128 || power.BatteryFlag == 255 || power.BatteryLifePercent == 255;
            if !no_battery {
                out.battery = Some(power.BatteryLifePercent.min(100) as f32 / 100.0);
                out.charging = power.ACLineStatus == 1;
            }
        }
    }
    out
}

const RUN_KEY: PCWSTR = w!("Software\\Microsoft\\Windows\\CurrentVersion\\Run");
const APPROVED_KEY: PCWSTR = w!("Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\StartupApproved\\Run");
const VALUE: PCWSTR = w!("Notchy");

fn open_key(path: PCWSTR, access: REG_SAM_FLAGS) -> Option<HKEY> {
    let mut key = HKEY::default();
    (unsafe { RegOpenKeyExW(HKEY_CURRENT_USER, path, None, access, &mut key) } == ERROR_SUCCESS).then_some(key)
}

fn run_command_line() -> String {
    let exe = std::env::current_exe().map(|p| p.display().to_string()).unwrap_or_default();
    format!("\"{exe}\" --autostart")
}

pub fn autostart() -> AutostartState {
    let Some(key) = open_key(RUN_KEY, KEY_QUERY_VALUE) else { return AutostartState::Off };
    let present = unsafe { RegQueryValueExW(key, VALUE, None, None, None, None) } == ERROR_SUCCESS;
    unsafe {
        let _ = RegCloseKey(key);
    }
    if !present {
        return AutostartState::Off;
    }
    if let Some(key) = open_key(APPROVED_KEY, KEY_QUERY_VALUE) {
        let mut data = [0u8; 12];
        let mut len = data.len() as u32;
        let ok = unsafe { RegQueryValueExW(key, VALUE, None, None, Some(data.as_mut_ptr()), Some(&mut len)) };
        unsafe {
            let _ = RegCloseKey(key);
        }
        if ok == ERROR_SUCCESS && len >= 1 && data[0] & 1 == 1 {
            return AutostartState::BlockedByWindows;
        }
    }
    AutostartState::On
}

pub fn set_autostart_with(on: bool, override_block: bool) {
    unsafe {
        let mut key = HKEY::default();
        if RegCreateKeyExW(
            HKEY_CURRENT_USER,
            RUN_KEY,
            None,
            PCWSTR::null(),
            REG_OPTION_NON_VOLATILE,
            KEY_SET_VALUE,
            None,
            &mut key,
            None,
        ) != ERROR_SUCCESS
        {
            log::warn!("autostart: can't open the Run key");
            return;
        }
        if on {
            let value = wide(&run_command_line());
            let bytes = std::slice::from_raw_parts(value.as_ptr() as *const u8, value.len() * 2);
            let _ = RegSetValueExW(key, VALUE, None, REG_SZ, Some(bytes));
        } else {
            let _ = RegDeleteValueW(key, VALUE);
        }
        let _ = RegCloseKey(key);
        if on && override_block
            && let Some(key) = open_key(APPROVED_KEY, KEY_SET_VALUE) {
                let enabled = [2u8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
                let _ = RegSetValueExW(key, VALUE, None, REG_BINARY, Some(&enabled));
                let _ = RegCloseKey(key);
            }
    }
}

pub fn set_autostart(on: bool) {
    set_autostart_with(on, true);
}

pub fn open(target: &str) {
    let t = HSTRING::from(target);
    unsafe {
        ShellExecuteW(None, w!("open"), &t, PCWSTR::null(), PCWSTR::null(), SW_SHOWNORMAL);
    }
}

pub fn open_path(path: &Path) {
    open(&path.display().to_string());
}

pub fn run_command(command: &str) {
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    let result = std::process::Command::new("cmd.exe").arg("/C").raw_arg(command).creation_flags(CREATE_NO_WINDOW).spawn();
    if let Err(err) = result {
        log::warn!("can't run shortcut command: {err}");
    }
}

pub fn wallpaper_path() -> Option<PathBuf> {
    let p = PathBuf::from(std::env::var_os("APPDATA")?)
        .join("Microsoft")
        .join("Windows")
        .join("Themes")
        .join("TranscodedWallpaper");
    p.is_file().then_some(p)
}

pub fn week_start() -> chrono::Weekday {
    use windows::Win32::Globalization::GetLocaleInfoEx;
    const LOCALE_IFIRSTDAYOFWEEK: u32 = 0x100C;
    let mut buf = [0u16; 4];
    let n = unsafe { GetLocaleInfoEx(PCWSTR::null(), LOCALE_IFIRSTDAYOFWEEK, Some(&mut buf)) };
    if n > 0 {
        let d = buf[0].wrapping_sub('0' as u16);
        if d <= 6 {
            return chrono::Weekday::try_from(d as u8).unwrap_or(chrono::Weekday::Mon);
        }
    }
    chrono::Weekday::Mon
}

fn font_installed(file: &str) -> bool {
    let dir = std::env::var_os("WINDIR").map(PathBuf::from).unwrap_or_else(|| PathBuf::from("C:\\Windows"));
    dir.join("Fonts").join(file).is_file()
}

pub fn icon_font() -> &'static str {
    static FONT: std::sync::OnceLock<&'static str> = std::sync::OnceLock::new();
    FONT.get_or_init(|| if font_installed("SegoeIcons.ttf") { "Segoe Fluent Icons" } else { "Segoe MDL2 Assets" })
}

pub fn text_font() -> &'static str {
    static FONT: std::sync::OnceLock<&'static str> = std::sync::OnceLock::new();
    FONT.get_or_init(|| if font_installed("SegUIVar.ttf") { "Segoe UI Variable Text" } else { "Segoe UI" })
}
