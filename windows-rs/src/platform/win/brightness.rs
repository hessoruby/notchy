use crate::platform::{emit, Event};
use std::mem::ManuallyDrop;
use std::sync::mpsc::{channel, Sender};
use std::sync::Mutex;
use windows::core::{BSTR, PCWSTR};
use windows::Win32::System::Com::{
    CoCreateInstance, CoSetProxyBlanket, CLSCTX_INPROC_SERVER, EOAC_NONE, RPC_C_AUTHN_LEVEL_CALL,
    RPC_C_IMP_LEVEL_IMPERSONATE,
};
use windows::Win32::System::Rpc::{RPC_C_AUTHN_WINNT, RPC_C_AUTHZ_NONE};
use windows::Win32::System::Variant::{VariantClear, VariantToUInt32, VARIANT, VARIANT_0, VARIANT_0_0, VARIANT_0_0_0, VT_BSTR, VT_I4};
use windows::Win32::System::Wmi::{
    IEnumWbemClassObject, IWbemClassObject, IWbemLocator, IWbemServices, WbemLocator, WBEM_FLAG_FORWARD_ONLY,
    WBEM_FLAG_RETURN_IMMEDIATELY, WBEM_GENERIC_FLAG_TYPE, WBEM_INFINITE,
};

enum Msg {
    Refresh,
    Set(f32),
}

static TX: Mutex<Option<Sender<Msg>>> = Mutex::new(None);

fn send(msg: Msg) {
    if let Some(tx) = TX.lock().unwrap_or_else(|e| e.into_inner()).as_ref() {
        let _ = tx.send(msg);
    }
}

pub fn refresh_brightness() {
    send(Msg::Refresh);
}

pub fn set_brightness(level: f32) {
    send(Msg::Set(level.clamp(0.0, 1.0)));
}

fn int_variant(v: i32) -> VARIANT {
    VARIANT {
        Anonymous: VARIANT_0 {
            Anonymous: ManuallyDrop::new(VARIANT_0_0 {
                vt: VT_I4,
                wReserved1: 0,
                wReserved2: 0,
                wReserved3: 0,
                Anonymous: VARIANT_0_0_0 { lVal: v },
            }),
        },
    }
}

fn connect() -> windows::core::Result<IWbemServices> {
    unsafe {
        let locator: IWbemLocator = CoCreateInstance(&WbemLocator, None, CLSCTX_INPROC_SERVER)?;
        let empty = BSTR::new();
        let services = locator.ConnectServer(&BSTR::from("ROOT\\WMI"), &empty, &empty, &empty, 0, &empty, None)?;
        CoSetProxyBlanket(
            &services,
            RPC_C_AUTHN_WINNT,
            RPC_C_AUTHZ_NONE,
            PCWSTR::null(),
            RPC_C_AUTHN_LEVEL_CALL,
            RPC_C_IMP_LEVEL_IMPERSONATE,
            None,
            EOAC_NONE,
        )?;
        Ok(services)
    }
}

fn first(services: &IWbemServices, query: &str) -> Option<IWbemClassObject> {
    unsafe {
        let flags = WBEM_GENERIC_FLAG_TYPE(WBEM_FLAG_FORWARD_ONLY.0 | WBEM_FLAG_RETURN_IMMEDIATELY.0);
        let rows: IEnumWbemClassObject = services.ExecQuery(&BSTR::from("WQL"), &BSTR::from(query), flags, None).ok()?;
        let mut objects = [None];
        let mut returned = 0u32;
        let _ = rows.Next(WBEM_INFINITE, &mut objects, &mut returned);
        if returned == 0 { None } else { objects[0].take() }
    }
}

fn read(services: &IWbemServices) -> Option<f32> {
    let row = first(services, "SELECT CurrentBrightness FROM WmiMonitorBrightness WHERE Active=TRUE")?;
    unsafe {
        let mut value = VARIANT::default();
        row.Get(windows::core::w!("CurrentBrightness"), 0, &mut value, None, None).ok()?;
        let level = VariantToUInt32(&value).ok();
        let _ = VariantClear(&mut value);
        level.map(|l| l.min(100) as f32 / 100.0)
    }
}

fn write(services: &IWbemServices, level: f32) -> windows::core::Result<()> {
    let Some(row) = first(services, "SELECT * FROM WmiMonitorBrightnessMethods WHERE Active=TRUE") else {
        return Ok(());
    };
    unsafe {
        let mut path = VARIANT::default();
        row.Get(windows::core::w!("__PATH"), 0, &mut path, None, None)?;
        let path_str = if path.Anonymous.Anonymous.vt == VT_BSTR {
            (*path.Anonymous.Anonymous.Anonymous.bstrVal).clone()
        } else {
            BSTR::new()
        };
        let _ = VariantClear(&mut path);

        let mut class = None;
        services.GetObject(&BSTR::from("WmiMonitorBrightnessMethods"), WBEM_GENERIC_FLAG_TYPE(0), None, Some(&mut class), None)?;
        let class = class.ok_or_else(windows::core::Error::empty)?;
        let mut in_sig = None;
        class.GetMethod(windows::core::w!("WmiSetBrightness"), 0, &mut in_sig, std::ptr::null_mut())?;
        let params = in_sig.ok_or_else(windows::core::Error::empty)?.SpawnInstance(0)?;
        params.Put(windows::core::w!("Timeout"), 0, &int_variant(0), 0)?;
        params.Put(windows::core::w!("Brightness"), 0, &int_variant((level * 100.0).round() as i32), 0)?;
        services.ExecMethod(&path_str, &BSTR::from("WmiSetBrightness"), WBEM_GENERIC_FLAG_TYPE(0), None, &params, None, None)?;
    }
    Ok(())
}

pub fn start_brightness() {
    let (tx, rx) = channel::<Msg>();
    *TX.lock().unwrap_or_else(|e| e.into_inner()) = Some(tx);
    std::thread::Builder::new()
        .name("notchy-brightness".into())
        .spawn(move || {
            super::init_mta();
            let services = match connect() {
                Ok(s) => s,
                Err(err) => {
                    log::info!("brightness: WMI unavailable ({err})");
                    emit(Event::Brightness(None));
                    return;
                }
            };
            emit(Event::Brightness(read(&services)));
            while let Ok(msg) = rx.recv() {
                let mut latest = msg;
                while let Ok(next) = rx.try_recv() {
                    if matches!(next, Msg::Set(_)) || matches!(latest, Msg::Refresh) {
                        latest = next;
                    }
                }
                if let Msg::Set(level) = latest
                    && let Err(err) = write(&services, level) {
                        log::info!("brightness: can't set ({err})");
                    }
                emit(Event::Brightness(read(&services)));
            }
        })
        .ok();
}
