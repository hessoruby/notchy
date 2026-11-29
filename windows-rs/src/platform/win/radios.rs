use crate::platform::{emit, Event};
use std::sync::mpsc::{channel, Sender};
use std::sync::Mutex;
use windows::Devices::Radios::{Radio, RadioAccessStatus, RadioKind, RadioState};
use windows::Foundation::TypedEventHandler;

enum Msg {
    Refresh,
    Set { wifi: bool, on: bool },
}

static TX: Mutex<Option<Sender<Msg>>> = Mutex::new(None);

pub fn set_radio(wifi: bool, on: bool) {
    if let Some(tx) = TX.lock().unwrap_or_else(|e| e.into_inner()).as_ref() {
        let _ = tx.send(Msg::Set { wifi, on });
    }
}

fn find(radios: &[Radio], kind: RadioKind) -> Option<&Radio> {
    radios.iter().find(|r| r.Kind().ok() == Some(kind))
}

fn is_on(r: Option<&Radio>) -> Option<bool> {
    r.and_then(|r| r.State().ok()).map(|s| s == RadioState::On)
}

pub fn start_radios() {
    let (tx, rx) = channel::<Msg>();
    *TX.lock().unwrap_or_else(|e| e.into_inner()) = Some(tx.clone());
    std::thread::Builder::new()
        .name("notchy-radios".into())
        .spawn(move || {
            super::init_mta();
            let allowed = Radio::RequestAccessAsync().and_then(|o| o.join()).map(|s| s == RadioAccessStatus::Allowed);
            if !matches!(allowed, Ok(true)) {
                log::info!("radios: access not allowed; Wi-Fi/Bluetooth switches hidden");
                emit(Event::Radios { wifi: None, bluetooth: None });
                return;
            }
            let radios: Vec<Radio> = match Radio::GetRadiosAsync().and_then(|o| o.join()) {
                Ok(list) => (0..list.Size().unwrap_or(0)).filter_map(|i| list.GetAt(i).ok()).collect(),
                Err(err) => {
                    log::warn!("radios: {err}");
                    Vec::new()
                }
            };
            for r in &radios {
                let wake = tx.clone();
                let _ = r.StateChanged(&TypedEventHandler::new(move |_, _| {
                    let _ = wake.send(Msg::Refresh);
                    Ok(())
                }));
            }
            let report = |radios: &[Radio]| {
                emit(Event::Radios {
                    wifi: is_on(find(radios, RadioKind::WiFi)),
                    bluetooth: is_on(find(radios, RadioKind::Bluetooth)),
                })
            };
            report(&radios);
            while let Ok(first) = rx.recv() {
                let mut batch = vec![first];
                while let Ok(m) = rx.try_recv() {
                    batch.push(m);
                }
                for msg in batch {
                    if let Msg::Set { wifi, on } = msg {
                        let kind = if wifi { RadioKind::WiFi } else { RadioKind::Bluetooth };
                        if let Some(r) = find(&radios, kind) {
                            let state = if on { RadioState::On } else { RadioState::Off };
                            if let Err(err) = r.SetStateAsync(state).and_then(|o| o.join()) {
                                log::warn!("radios: can't switch ({err})");
                            }
                        }
                    }
                }
                report(&radios);
            }
        })
        .ok();
}
