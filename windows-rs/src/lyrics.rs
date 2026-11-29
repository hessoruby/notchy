use serde::Deserialize;

#[derive(Debug, Clone, PartialEq)]
pub struct Line {
    pub time: f64,
    pub text: String,
}

#[derive(Debug, Clone, PartialEq)]
pub enum Lyrics {
    Synced(Vec<Line>),
    Plain(String),
    Missing,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Response {
    #[serde(default)]
    synced_lyrics: Option<String>,
    #[serde(default)]
    plain_lyrics: Option<String>,
}

pub fn parse_lrc(text: &str) -> Vec<Line> {
    let mut out = Vec::new();
    for raw in text.lines() {
        let mut rest = raw.trim();
        let mut times = Vec::new();
        while let Some(stripped) = rest.strip_prefix('[') {
            let Some(end) = stripped.find(']') else { break };
            if let Some(t) = parse_tag(&stripped[..end]) {
                times.push(t);
            } else {
                break;
            }
            rest = stripped[end + 1..].trim_start();
        }
        for t in times {
            out.push(Line { time: t, text: rest.trim().to_owned() });
        }
    }
    out.sort_by(|a, b| a.time.partial_cmp(&b.time).unwrap_or(std::cmp::Ordering::Equal));
    out
}

fn parse_tag(tag: &str) -> Option<f64> {
    let (m, s) = tag.split_once(':')?;
    let m: f64 = m.trim().parse().ok()?;
    let s: f64 = s.trim().parse().ok()?;
    (m >= 0.0 && (0.0..60.0).contains(&s)).then_some(m * 60.0 + s)
}

pub fn parse_response(body: &str) -> Lyrics {
    let Ok(r) = serde_json::from_str::<Response>(body) else { return Lyrics::Missing };
    if let Some(synced) = r.synced_lyrics.filter(|s| !s.trim().is_empty()) {
        let lines = parse_lrc(&synced);
        if !lines.is_empty() {
            return Lyrics::Synced(lines);
        }
    }
    match r.plain_lyrics.filter(|s| !s.trim().is_empty()) {
        Some(p) => Lyrics::Plain(p),
        None => Lyrics::Missing,
    }
}

pub fn current_index(lines: &[Line], position: f64) -> i32 {
    let mut idx = -1;
    for (i, l) in lines.iter().enumerate() {
        if l.time <= position + 0.15 {
            idx = i as i32;
        } else {
            break;
        }
    }
    idx
}

fn encode(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for b in s.bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => out.push(b as char),
            _ => out.push_str(&format!("%{b:02X}")),
        }
    }
    out
}

pub fn request_url(title: &str, artist: &str, album: &str, length: f64) -> String {
    let mut url = format!("https://lrclib.net/api/get?track_name={}&artist_name={}", encode(title), encode(artist));
    if !album.is_empty() {
        url.push_str(&format!("&album_name={}", encode(album)));
    }
    if length > 0.0 {
        url.push_str(&format!("&duration={}", length.round() as i64));
    }
    url
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_lrc_with_multiple_tags_and_metadata() {
        let lines = parse_lrc("[ar:Someone]\n[00:12.50] Hello\n[01:02.00][00:05.00] Chorus\n[00:20.00]\n");
        assert_eq!(lines.len(), 4);
        assert_eq!(lines[0], Line { time: 5.0, text: "Chorus".into() });
        assert_eq!(lines[1].time, 12.5);
        assert_eq!(lines[2].text, "");
        assert_eq!(lines[3].time, 62.0);
        assert_eq!(current_index(&lines, 0.0), -1);
        assert_eq!(current_index(&lines, 12.4), 1);
        assert_eq!(current_index(&lines, 999.0), 3);
    }

    #[test]
    fn response_prefers_synced_then_plain() {
        assert!(matches!(parse_response(r#"{"syncedLyrics": "[00:01.00] a", "plainLyrics": "a"}"#), Lyrics::Synced(_)));
        assert_eq!(parse_response(r#"{"syncedLyrics": null, "plainLyrics": "words"}"#), Lyrics::Plain("words".into()));
        assert_eq!(parse_response(r#"{"syncedLyrics": "", "plainLyrics": ""}"#), Lyrics::Missing);
        assert_eq!(parse_response("not json"), Lyrics::Missing);
    }

    #[test]
    fn url_is_encoded() {
        let u = request_url("Rock & Roll", "AC/DC", "", 201.6);
        assert_eq!(u, "https://lrclib.net/api/get?track_name=Rock%20%26%20Roll&artist_name=AC%2FDC&duration=202");
    }
}
