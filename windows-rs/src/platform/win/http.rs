use crate::platform::{emit, Event};
use windows::core::HSTRING;
use windows::Foundation::Uri;
use windows::Storage::Streams::DataReader;
use windows::Web::Http::HttpClient;

const USER_AGENT: &str = "Notchy/0.2 (+https://github.com/hessoruby/notchy)";
const MAX_BYTES: u32 = 4 * 1024 * 1024;

fn get(url: &str) -> Result<Vec<u8>, String> {
    let client = HttpClient::new().map_err(|e| e.to_string())?;
    if let Ok(headers) = client.DefaultRequestHeaders()
        && let Ok(ua) = headers.UserAgent() {
            let _ = ua.TryParseAdd(&HSTRING::from(USER_AGENT));
        }
    let uri = Uri::CreateUri(&HSTRING::from(url)).map_err(|e| e.to_string())?;
    let response = client.GetAsync(&uri).and_then(|o| o.join()).map_err(|e| e.message().to_string())?;
    let status = response.StatusCode().map_err(|e| e.to_string())?.0;
    if status != 200 {
        return Err(format!("HTTP {status}"));
    }
    let buffer = response
        .Content()
        .and_then(|c| c.ReadAsBufferAsync())
        .and_then(|o| o.join())
        .map_err(|e| e.to_string())?;
    let len = buffer.Length().map_err(|e| e.to_string())?;
    if len > MAX_BYTES {
        return Err("response too large".into());
    }
    let reader = DataReader::FromBuffer(&buffer).map_err(|e| e.to_string())?;
    let mut bytes = vec![0u8; len as usize];
    reader.ReadBytes(&mut bytes).map_err(|e| e.to_string())?;
    Ok(bytes)
}

pub fn http_get(tag: String, url: String) {
    std::thread::spawn(move || {
        super::init_mta();
        let result = get(&url);
        if let Err(err) = &result {
            let kind = tag.split(':').next().unwrap_or("request");
            log::info!("http: {kind} failed ({err})");
        }
        emit(Event::Http { tag, result });
    });
}
