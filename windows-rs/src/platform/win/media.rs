use crate::platform::{decode_image, emit, Event, MediaCommand, MediaState};
use std::sync::mpsc::{channel, RecvTimeoutError, Sender};
use std::sync::Mutex;
use std::hash::{DefaultHasher, Hash, Hasher};
use std::time::{Duration, Instant};
use windows::Foundation::TypedEventHandler;
use windows::Media::Control::{
    GlobalSystemMediaTransportControlsSession as Session,
    GlobalSystemMediaTransportControlsSessionManager as Manager,
    GlobalSystemMediaTransportControlsSessionPlaybackStatus as Status,
};
use windows::Storage::Streams::DataReader;
use windows::Win32::System::SystemInformation::GetSystemTimeAsFileTime;

enum Msg {
    Refresh,
    Command(MediaCommand),
}

static TX: Mutex<Option<Sender<Msg>>> = Mutex::new(None);

pub fn media_command(cmd: MediaCommand) {
    if let Some(tx) = TX.lock().unwrap_or_else(|e| e.into_inner()).as_ref() {
        let _ = tx.send(Msg::Command(cmd));
    }
}

pub fn start_media() {
    let (tx, rx) = channel::<Msg>();
    *TX.lock().unwrap_or_else(|e| e.into_inner()) = Some(tx.clone());
    std::thread::Builder::new()
        .name("notchy-media".into())
        .spawn(move || {
            super::init_mta();
            let manager = match Manager::RequestAsync().and_then(|op| op.join()) {
                Ok(m) => m,
                Err(err) => {
                    log::warn!("media: session manager unavailable ({err})");
                    return;
                }
            };
            let wake = tx.clone();
            let _ = manager.CurrentSessionChanged(&TypedEventHandler::new(move |_, _| {
                let _ = wake.send(Msg::Refresh);
                Ok(())
            }));
            let mut watched: Option<(Session, [i64; 3])> = None;
            let mut last_track = (String::new(), String::new());
            let mut last_state: Option<MediaState> = None;
            let mut art_hash: Option<u64> = None;
            let mut art_recheck: Option<(Instant, u8)> = None;
            let mut start_ticks = 0i64;
            loop {
                let session = manager.GetCurrentSession().ok();
                let same = match (&watched, &session) {
                    (Some((w, _)), Some(s)) => w == s,
                    (None, None) => true,
                    _ => false,
                };
                if !same {
                    if let Some((old, tokens)) = watched.take() {
                        let _ = old.RemoveMediaPropertiesChanged(tokens[0]);
                        let _ = old.RemovePlaybackInfoChanged(tokens[1]);
                        let _ = old.RemoveTimelinePropertiesChanged(tokens[2]);
                    }
                    if let Some(s) = &session {
                        watched = Some((s.clone(), subscribe(s, &tx)));
                    }
                }
                let read = session.as_ref().and_then(|s| read_state(s).ok());
                let state = read.map(|(st, start)| {
                    start_ticks = start;
                    st
                });
                if let (Some(s), Some(st)) = (&session, &state) {
                    let track = (st.title.clone(), st.artist.clone());
                    let recheck_due = art_recheck.is_some_and(|(at, _)| Instant::now() >= at);
                    if track != last_track || recheck_due {
                        let new_track = track != last_track;
                        last_track = track;
                        let art = read_art(s);
                        let hash = art.as_ref().map(|p| {
                            let mut h = DefaultHasher::new();
                            p.rgba.hash(&mut h);
                            h.finish()
                        });
                        if new_track || hash != art_hash {
                            art_hash = hash;
                            emit(Event::MediaArt(art));
                        }
                        art_recheck = match (new_track, art_recheck) {
                            (true, _) => Some((Instant::now() + Duration::from_millis(900), 2)),
                            (false, Some((_, left))) if left > 1 => Some((Instant::now() + Duration::from_millis(1500), left - 1)),
                            _ => None,
                        };
                    }
                } else if !last_track.0.is_empty() {
                    last_track = Default::default();
                    art_hash = None;
                    art_recheck = None;
                    emit(Event::MediaArt(None));
                }
                if state != last_state {
                    last_state = state.clone();
                    emit(Event::Media(state));
                }
                let wait = art_recheck
                    .map(|(at, _)| at.saturating_duration_since(Instant::now()))
                    .unwrap_or(Duration::from_secs(5))
                    .min(Duration::from_secs(5));
                match rx.recv_timeout(wait) {
                    Ok(Msg::Refresh) | Err(RecvTimeoutError::Timeout) => {}
                    Ok(Msg::Command(cmd)) => {
                        if let Some(s) = &session {
                            run_command(s, cmd, start_ticks);
                        }
                        std::thread::sleep(Duration::from_millis(150));
                    }
                    Err(RecvTimeoutError::Disconnected) => break,
                }
                while let Ok(msg) = rx.try_recv() {
                    if let (Msg::Command(cmd), Some(s)) = (msg, &session) {
                        run_command(s, cmd, start_ticks);
                    }
                }
            }
        })
        .ok();
}

fn subscribe(s: &Session, tx: &Sender<Msg>) -> [i64; 3] {
    let (a, b, c) = (tx.clone(), tx.clone(), tx.clone());
    let t0 = s
        .MediaPropertiesChanged(&TypedEventHandler::new(move |_, _| {
            let _ = a.send(Msg::Refresh);
            Ok(())
        }))
        .unwrap_or_default();
    let t1 = s
        .PlaybackInfoChanged(&TypedEventHandler::new(move |_, _| {
            let _ = b.send(Msg::Refresh);
            Ok(())
        }))
        .unwrap_or_default();
    let t2 = s
        .TimelinePropertiesChanged(&TypedEventHandler::new(move |_, _| {
            let _ = c.send(Msg::Refresh);
            Ok(())
        }))
        .unwrap_or_default();
    [t0, t1, t2]
}

fn run_command(s: &Session, cmd: MediaCommand, start: i64) {
    let result = match cmd {
        MediaCommand::Toggle => s.TryTogglePlayPauseAsync().and_then(|o| o.join()),
        MediaCommand::Next => s.TrySkipNextAsync().and_then(|o| o.join()),
        MediaCommand::Previous => s.TrySkipPreviousAsync().and_then(|o| o.join()),
        MediaCommand::Shuffle(on) => s.TryChangeShuffleActiveAsync(on).and_then(|o| o.join()),
        MediaCommand::Seek(secs) => s.TryChangePlaybackPositionAsync(start + secs as i64 * 10_000_000).and_then(|o| o.join()),
    };
    if let Err(err) = result {
        log::debug!("media: {cmd:?} failed ({err})");
    }
}

fn now_ticks() -> i64 {
    let ft = unsafe { GetSystemTimeAsFileTime() };
    (((ft.dwHighDateTime as u64) << 32) | ft.dwLowDateTime as u64) as i64
}

fn read_state(s: &Session) -> windows::core::Result<(MediaState, i64)> {
    let props = s.TryGetMediaPropertiesAsync()?.join()?;
    let info = s.GetPlaybackInfo()?;
    let timeline = s.GetTimelineProperties()?;
    let playing = info.PlaybackStatus()? == Status::Playing;
    let controls = info.Controls()?;
    let start = timeline.StartTime().map(|t| t.Duration).unwrap_or(0);
    let end = timeline.EndTime().map(|t| t.Duration).unwrap_or(0);
    let mut position = timeline.Position().map(|t| t.Duration).unwrap_or(0) - start;
    if playing
        && let Ok(updated) = timeline.LastUpdatedTime() {
            let elapsed = now_ticks() - updated.UniversalTime;
            if elapsed > 0 && elapsed < 24 * 3600 * 10_000_000 {
                position += elapsed;
            }
        }
    let length = (end - start).max(0) as f64 / 1e7;
    let position = (position.max(0) as f64 / 1e7).min(if length > 0.0 { length } else { f64::MAX });
    let shuffle = if controls.IsShuffleEnabled().unwrap_or(false) {
        info.IsShuffleActive().ok().and_then(|r| r.Value().ok())
    } else {
        None
    };
    Ok((MediaState {
        title: props.Title()?.to_string(),
        artist: props.Artist().map(|a| a.to_string()).unwrap_or_default(),
        album: props.AlbumTitle().map(|a| a.to_string()).unwrap_or_default(),
        playing,
        position,
        length,
        can_seek: controls.IsPlaybackPositionEnabled().unwrap_or(false) && length > 0.0,
        shuffle,
    }, start))
}

fn read_art(s: &Session) -> Option<crate::platform::Pixels> {
    let props = s.TryGetMediaPropertiesAsync().ok()?.join().ok()?;
    let stream = props.Thumbnail().ok()?.OpenReadAsync().ok()?.join().ok()?;
    let size = stream.Size().ok()?;
    if size == 0 || size > 8 * 1024 * 1024 {
        return None;
    }
    let reader = DataReader::CreateDataReader(&stream).ok()?;
    reader.LoadAsync(size as u32).ok()?.join().ok()?;
    let mut bytes = vec![0u8; size as usize];
    reader.ReadBytes(&mut bytes).ok()?;
    decode_image(&bytes, 192)
}
