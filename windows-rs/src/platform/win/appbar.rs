use super::{hwnd, wide};
use crate::platform::{emit, Event, Monitor};
use std::sync::Mutex;
use windows::core::{w, PCWSTR};
use windows::Win32::Foundation::{HWND, LPARAM, LRESULT, RECT, WPARAM};
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::UI::Shell::{SHAppBarMessage, ABE_TOP, ABM_NEW, ABM_QUERYPOS, ABM_REMOVE, ABM_SETPOS, APPBARDATA};
use windows::Win32::UI::WindowsAndMessaging::*;

const CLASS: PCWSTR = w!("NotchyAppBar");
const CALLBACK: u32 = WM_APP + 1;
const ABN_POSCHANGED: usize = 1;
const ABN_FULLSCREENAPP: usize = 2;

struct Bar {
    monitor: String,
    hwnd: isize,
    reserved: Option<RECT>,
}

static BARS: Mutex<Vec<Bar>> = Mutex::new(Vec::new());

fn data(h: isize) -> APPBARDATA {
    APPBARDATA {
        cbSize: std::mem::size_of::<APPBARDATA>() as u32,
        hWnd: hwnd(h),
        uCallbackMessage: CALLBACK,
        uEdge: ABE_TOP,
        ..Default::default()
    }
}

fn register_class() {
    use std::sync::Once;
    static ONCE: Once = Once::new();
    ONCE.call_once(|| unsafe {
        let class = WNDCLASSEXW {
            cbSize: std::mem::size_of::<WNDCLASSEXW>() as u32,
            lpfnWndProc: Some(bar_proc),
            hInstance: GetModuleHandleW(None).unwrap_or_default().into(),
            lpszClassName: CLASS,
            ..Default::default()
        };
        RegisterClassExW(&class);
    });
}

fn create_bar(monitor: &str) -> Option<isize> {
    register_class();
    unsafe {
        let title = wide(&format!("Notchy AppBar {monitor}"));
        let h = CreateWindowExW(
            WS_EX_TOOLWINDOW,
            CLASS,
            PCWSTR(title.as_ptr()),
            WS_POPUP,
            0,
            0,
            0,
            0,
            None,
            None,
            Some(GetModuleHandleW(None).ok()?.into()),
            None,
        )
        .ok()?;
        let name = Box::into_raw(Box::new(monitor.to_owned()));
        SetWindowLongPtrW(h, GWLP_USERDATA, name as isize);
        let mut abd = data(h.0 as isize);
        if SHAppBarMessage(ABM_NEW, &mut abd) == 0 {
            log::warn!("AppBar registration failed on {monitor}");
            destroy(h.0 as isize);
            return None;
        }
        Some(h.0 as isize)
    }
}

fn destroy(h: isize) {
    unsafe {
        let name = GetWindowLongPtrW(hwnd(h), GWLP_USERDATA) as *mut String;
        SetWindowLongPtrW(hwnd(h), GWLP_USERDATA, 0);
        let _ = DestroyWindow(hwnd(h));
        if !name.is_null() {
            drop(Box::from_raw(name));
        }
    }
}

unsafe extern "system" fn bar_proc(h: HWND, msg: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    if msg == CALLBACK {
        match wparam.0 {
            ABN_FULLSCREENAPP => {
                let name = unsafe { GetWindowLongPtrW(h, GWLP_USERDATA) } as *const String;
                if !name.is_null() {
                    let monitor = unsafe { (*name).clone() };
                    emit(Event::Fullscreen { monitor, active: lparam.0 != 0 });
                }
            }
            ABN_POSCHANGED => emit(Event::DisplayChanged),
            _ => {}
        }
        return LRESULT(0);
    }
    unsafe { DefWindowProcW(h, msg, wparam, lparam) }
}

pub fn reserve_top(monitor: &Monitor, height: i32, reserve: bool) -> i32 {
    let mut bars = BARS.lock().unwrap_or_else(|e| e.into_inner());
    if !bars.iter().any(|b| b.monitor == monitor.name) {
        let Some(h) = create_bar(&monitor.name) else { return monitor.rect.y };
        bars.push(Bar { monitor: monitor.name.clone(), hwnd: h, reserved: None });
    }
    let bar = bars.iter_mut().find(|b| b.monitor == monitor.name).expect("just added");
    let m = monitor.rect;
    let mut abd = data(bar.hwnd);
    abd.rc = RECT { left: m.x, top: m.y, right: m.x + m.w, bottom: m.y + if reserve { height } else { 0 } };
    unsafe {
        SHAppBarMessage(ABM_QUERYPOS, &mut abd);
    }
    abd.rc.bottom = abd.rc.top + if reserve { height } else { 0 };
    let top = abd.rc.top;
    let wanted = reserve.then_some(abd.rc);
    if bar.reserved != wanted {
        unsafe {
            SHAppBarMessage(ABM_SETPOS, &mut abd);
        }
        bar.reserved = wanted;
    }
    top
}

pub fn release_appbars_except(keep: &[String]) {
    let mut bars = BARS.lock().unwrap_or_else(|e| e.into_inner());
    bars.retain(|b| {
        if keep.contains(&b.monitor) {
            return true;
        }
        release(b.hwnd);
        false
    });
}

pub fn release_all_appbars() {
    let mut bars = match BARS.try_lock() {
        Ok(b) => b,
        Err(std::sync::TryLockError::Poisoned(p)) => p.into_inner(),
        Err(std::sync::TryLockError::WouldBlock) => return release_unlocked(),
    };
    for b in bars.drain(..) {
        release(b.hwnd);
    }
}

fn release(h: isize) {
    unsafe {
        let mut abd = data(h);
        SHAppBarMessage(ABM_REMOVE, &mut abd);
    }
    destroy(h);
}

fn release_unlocked() {
    unsafe {
        let mut found: Vec<isize> = Vec::new();
        let mut after: Option<HWND> = None;
        while let Ok(h) = FindWindowExW(None, after, CLASS, PCWSTR::null()) {
            found.push(h.0 as isize);
            after = Some(h);
        }
        for h in found {
            let mut abd = data(h);
            SHAppBarMessage(ABM_REMOVE, &mut abd);
        }
    }
}
