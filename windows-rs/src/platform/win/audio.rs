#![allow(non_snake_case)]

use super::wide;
use crate::platform::{emit, AudioDevice, Event};
use std::ffi::c_void;
use std::sync::mpsc::{channel, Sender};
use std::sync::Mutex;
use windows::core::{implement, interface, IUnknown, IUnknown_Vtbl, GUID, HRESULT, PCWSTR};
use windows::Win32::Devices::FunctionDiscovery::PKEY_Device_FriendlyName;
use windows::Win32::Foundation::PROPERTYKEY;
use windows::Win32::Media::Audio::Endpoints::{
    IAudioEndpointVolume, IAudioEndpointVolumeCallback, IAudioEndpointVolumeCallback_Impl,
};
use windows::Win32::Media::Audio::{
    eCapture, eCommunications, eConsole, eMultimedia, eRender, EDataFlow, ERole, IMMDevice, IMMDeviceEnumerator,
    IMMNotificationClient, IMMNotificationClient_Impl, MMDeviceEnumerator, AUDIO_VOLUME_NOTIFICATION_DATA,
    DEVICE_STATE, DEVICE_STATE_ACTIVE,
};
use windows::Win32::System::Com::StructuredStorage::{PropVariantClear, PropVariantToStringAlloc};
use windows::Win32::System::Com::{CoCreateInstance, CoTaskMemFree, CLSCTX_ALL, STGM_READ};

enum Msg {
    Rebind,
    Volume(f32),
    Mute(bool),
    MicMute(bool),
    Default(String),
}

static TX: Mutex<Option<Sender<Msg>>> = Mutex::new(None);

fn send(msg: Msg) {
    if let Some(tx) = TX.lock().unwrap_or_else(|e| e.into_inner()).as_ref() {
        let _ = tx.send(msg);
    }
}

pub fn set_volume(level: f32) {
    send(Msg::Volume(level.clamp(0.0, 1.0)));
}
pub fn set_muted(muted: bool) {
    send(Msg::Mute(muted));
}
pub fn set_mic_muted(muted: bool) {
    send(Msg::MicMute(muted));
}
pub fn set_default_device(id: &str) {
    send(Msg::Default(id.to_owned()));
}

#[implement(IAudioEndpointVolumeCallback)]
struct SpeakerCallback;

impl IAudioEndpointVolumeCallback_Impl for SpeakerCallback_Impl {
    fn OnNotify(&self, data: *mut AUDIO_VOLUME_NOTIFICATION_DATA) -> windows::core::Result<()> {
        if let Some(d) = unsafe { data.as_ref() } {
            emit(Event::Volume { level: d.fMasterVolume, muted: d.bMuted.as_bool() });
        }
        Ok(())
    }
}

#[implement(IAudioEndpointVolumeCallback)]
struct MicCallback;

impl IAudioEndpointVolumeCallback_Impl for MicCallback_Impl {
    fn OnNotify(&self, data: *mut AUDIO_VOLUME_NOTIFICATION_DATA) -> windows::core::Result<()> {
        if let Some(d) = unsafe { data.as_ref() } {
            emit(Event::Mic { muted: d.bMuted.as_bool() });
        }
        Ok(())
    }
}

#[implement(IMMNotificationClient)]
struct DeviceWatcher {
    tx: Sender<Msg>,
}

impl IMMNotificationClient_Impl for DeviceWatcher_Impl {
    fn OnDeviceStateChanged(&self, _id: &PCWSTR, _state: DEVICE_STATE) -> windows::core::Result<()> {
        let _ = self.tx.send(Msg::Rebind);
        Ok(())
    }
    fn OnDeviceAdded(&self, _id: &PCWSTR) -> windows::core::Result<()> {
        let _ = self.tx.send(Msg::Rebind);
        Ok(())
    }
    fn OnDeviceRemoved(&self, _id: &PCWSTR) -> windows::core::Result<()> {
        let _ = self.tx.send(Msg::Rebind);
        Ok(())
    }
    fn OnDefaultDeviceChanged(&self, _flow: EDataFlow, role: ERole, _id: &PCWSTR) -> windows::core::Result<()> {
        if role == eConsole {
            let _ = self.tx.send(Msg::Rebind);
        }
        Ok(())
    }
    fn OnPropertyValueChanged(&self, _id: &PCWSTR, _key: &PROPERTYKEY) -> windows::core::Result<()> {
        Ok(())
    }
}

#[interface("f8679f50-850a-41cf-9c72-430f290290c8")]
unsafe trait IPolicyConfig: IUnknown {
    fn GetMixFormat(&self, id: PCWSTR, format: *mut *mut c_void) -> HRESULT;
    fn GetDeviceFormat(&self, id: PCWSTR, default: i32, format: *mut *mut c_void) -> HRESULT;
    fn ResetDeviceFormat(&self, id: PCWSTR) -> HRESULT;
    fn SetDeviceFormat(&self, id: PCWSTR, endpoint: *mut c_void, mix: *mut c_void) -> HRESULT;
    fn GetProcessingPeriod(&self, id: PCWSTR, default: i32, period: *mut i64, min: *mut i64) -> HRESULT;
    fn SetProcessingPeriod(&self, id: PCWSTR, period: *mut i64) -> HRESULT;
    fn GetShareMode(&self, id: PCWSTR, mode: *mut c_void) -> HRESULT;
    fn SetShareMode(&self, id: PCWSTR, mode: *mut c_void) -> HRESULT;
    fn GetPropertyValue(&self, id: PCWSTR, store: i32, key: *const c_void, value: *mut c_void) -> HRESULT;
    fn SetPropertyValue(&self, id: PCWSTR, store: i32, key: *const c_void, value: *mut c_void) -> HRESULT;
    fn SetDefaultEndpoint(&self, id: PCWSTR, role: ERole) -> HRESULT;
    fn SetEndpointVisibility(&self, id: PCWSTR, visible: i32) -> HRESULT;
}

const CLSID_POLICY_CONFIG: GUID = GUID::from_u128(0x870af99c_171d_4f9e_af0d_e63df40c2bc9);

struct Bound {
    speaker: Option<IAudioEndpointVolume>,
    mic: Option<IAudioEndpointVolume>,
    speaker_cb: IAudioEndpointVolumeCallback,
    mic_cb: IAudioEndpointVolumeCallback,
}

impl Bound {
    fn unbind(&mut self) {
        unsafe {
            if let Some(s) = self.speaker.take() {
                let _ = s.UnregisterControlChangeNotify(&self.speaker_cb);
            }
            if let Some(m) = self.mic.take() {
                let _ = m.UnregisterControlChangeNotify(&self.mic_cb);
            }
        }
    }

    fn bind(&mut self, enumerator: &IMMDeviceEnumerator) {
        self.unbind();
        unsafe {
            self.speaker = endpoint(enumerator, eRender);
            if let Some(s) = &self.speaker {
                let _ = s.RegisterControlChangeNotify(&self.speaker_cb);
                let level = s.GetMasterVolumeLevelScalar().unwrap_or(0.0);
                let muted = s.GetMute().map(|b| b.as_bool()).unwrap_or(false);
                emit(Event::Volume { level, muted });
            }
            self.mic = endpoint(enumerator, eCapture);
            if let Some(m) = &self.mic {
                let _ = m.RegisterControlChangeNotify(&self.mic_cb);
                emit(Event::Mic { muted: m.GetMute().map(|b| b.as_bool()).unwrap_or(false) });
            }
        }
        emit(Event::AudioDevices(list_outputs(enumerator)));
    }
}

unsafe fn endpoint(enumerator: &IMMDeviceEnumerator, flow: EDataFlow) -> Option<IAudioEndpointVolume> {
    let device = unsafe { enumerator.GetDefaultAudioEndpoint(flow, eConsole) }.ok()?;
    unsafe { device.Activate::<IAudioEndpointVolume>(CLSCTX_ALL, None) }.ok()
}

fn device_id(device: &IMMDevice) -> Option<String> {
    unsafe {
        let p = device.GetId().ok()?;
        let s = p.to_string().ok();
        CoTaskMemFree(Some(p.0 as *const c_void));
        s
    }
}

fn friendly_name(device: &IMMDevice) -> Option<String> {
    unsafe {
        let store = device.OpenPropertyStore(STGM_READ).ok()?;
        let mut value = store.GetValue(&PKEY_Device_FriendlyName).ok()?;
        let text = PropVariantToStringAlloc(&value).ok().map(|p| {
            let s = p.to_string().unwrap_or_default();
            CoTaskMemFree(Some(p.0 as *const c_void));
            s
        });
        let _ = PropVariantClear(&mut value);
        text
    }
}

fn list_outputs(enumerator: &IMMDeviceEnumerator) -> Vec<AudioDevice> {
    let mut out = Vec::new();
    unsafe {
        let default_id = enumerator.GetDefaultAudioEndpoint(eRender, eConsole).ok().and_then(|d| device_id(&d));
        let Ok(collection) = enumerator.EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE) else { return out };
        let count = collection.GetCount().unwrap_or(0);
        for i in 0..count {
            let Ok(device) = collection.Item(i) else { continue };
            let Some(id) = device_id(&device) else { continue };
            let name = friendly_name(&device).unwrap_or_else(|| "Speakers".into());
            out.push(AudioDevice { default: Some(&id) == default_id.as_ref(), id, name });
        }
    }
    out
}

fn make_default(id: &str) {
    unsafe {
        let policy: windows::core::Result<IPolicyConfig> = CoCreateInstance(&CLSID_POLICY_CONFIG, None, CLSCTX_ALL);
        match policy {
            Ok(p) => {
                let w = wide(id);
                for role in [eConsole, eMultimedia, eCommunications] {
                    let _ = p.SetDefaultEndpoint(PCWSTR(w.as_ptr()), role);
                }
            }
            Err(err) => log::warn!("audio: can't switch output ({err})"),
        }
    }
}

pub fn start_audio() {
    let (tx, rx) = channel::<Msg>();
    *TX.lock().unwrap_or_else(|e| e.into_inner()) = Some(tx.clone());
    std::thread::Builder::new()
        .name("notchy-audio".into())
        .spawn(move || {
            super::init_mta();
            let enumerator: IMMDeviceEnumerator = match unsafe { CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL) } {
                Ok(e) => e,
                Err(err) => {
                    log::warn!("audio: Core Audio unavailable ({err})");
                    return;
                }
            };
            let watcher: IMMNotificationClient = DeviceWatcher { tx: tx.clone() }.into();
            unsafe {
                let _ = enumerator.RegisterEndpointNotificationCallback(&watcher);
            }
            let mut bound = Bound { speaker: None, mic: None, speaker_cb: SpeakerCallback.into(), mic_cb: MicCallback.into() };
            bound.bind(&enumerator);
            while let Ok(msg) = rx.recv() {
                unsafe {
                    match msg {
                        Msg::Rebind => {
                            let mut later = Vec::new();
                            while let Ok(m) = rx.try_recv() {
                                if !matches!(m, Msg::Rebind) {
                                    later.push(m);
                                }
                            }
                            bound.bind(&enumerator);
                            for m in later {
                                let _ = tx.send(m);
                            }
                        }
                        Msg::Volume(mut v) => {
                            while let Ok(next) = rx.try_recv() {
                                match next {
                                    Msg::Volume(n) => v = n,
                                    other => {
                                        let _ = tx.send(other);
                                        break;
                                    }
                                }
                            }
                            if let Some(s) = &bound.speaker {
                                let _ = s.SetMasterVolumeLevelScalar(v, std::ptr::null());
                                if v > 0.0 {
                                    let _ = s.SetMute(false, std::ptr::null());
                                }
                            }
                        }
                        Msg::Mute(m) => {
                            if let Some(s) = &bound.speaker {
                                let _ = s.SetMute(m, std::ptr::null());
                            }
                        }
                        Msg::MicMute(m) => {
                            if let Some(mic) = &bound.mic {
                                let _ = mic.SetMute(m, std::ptr::null());
                            }
                        }
                        Msg::Default(id) => {
                            make_default(&id);
                            bound.bind(&enumerator);
                        }
                    }
                }
            }
            bound.unbind();
        })
        .ok();
}
