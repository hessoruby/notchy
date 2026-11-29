use crate::shelf::Kind;

const TABLE: &[(&str, u32)] = &[
    ("folder", 0xE8B7),
    ("folder_open", 0xED25),
    ("download", 0xE896),
    ("upload", 0xE898),
    ("terminal", 0xE756),
    ("public", 0xE774),
    ("language", 0xE774),
    ("web", 0xE774),
    ("globe", 0xE774),
    ("travel_explore", 0xE909),
    ("mail", 0xE715),
    ("email", 0xE715),
    ("link", 0xE71B),
    ("code", 0xE943),
    ("calculate", 0xE8EF),
    ("calculator", 0xE8EF),
    ("settings", 0xE713),
    ("tune", 0xE713),
    ("home", 0xE80F),
    ("music_note", 0xEC4F),
    ("music", 0xEC4F),
    ("headphones", 0xE7F6),
    ("speaker", 0xE7F5),
    ("photo", 0xE91B),
    ("image", 0xE8B9),
    ("photo_camera", 0xE722),
    ("camera", 0xE722),
    ("videocam", 0xE714),
    ("movie", 0xE8B2),
    ("star", 0xE734),
    ("favorite", 0xEB51),
    ("sports_esports", 0xE7FC),
    ("game", 0xE7FC),
    ("chat", 0xE8F2),
    ("forum", 0xE8F2),
    ("person", 0xE77B),
    ("group", 0xE716),
    ("people", 0xE716),
    ("shopping_cart", 0xE719),
    ("store", 0xE719),
    ("cloud", 0xE753),
    ("lightbulb", 0xEA80),
    ("coffee", 0xEC32),
    ("alarm", 0xEB50),
    ("tv", 0xE7F4),
    ("devices", 0xE772),
    ("phone", 0xE717),
    ("smartphone", 0xE717),
    ("search", 0xE721),
    ("help", 0xE897),
    ("info", 0xE946),
    ("lock", 0xE72E),
    ("edit", 0xE70F),
    ("description", 0xE8A5),
    ("article", 0xE8A5),
    ("calendar_month", 0xE787),
    ("calendar_today", 0xE787),
    ("checklist", 0xE9D5),
    ("apps", 0xE71D),
    ("bookmark", 0xE8A4),
    ("push_pin", 0xE718),
    ("refresh", 0xE72C),
    ("timer", 0xE916),
    ("schedule", 0xE917),
    ("bolt", 0xE945),
];

pub fn glyph(name: &str, is_url: bool) -> String {
    let name = name.trim();
    if let Some(hex) = name.strip_prefix("U+").or_else(|| name.strip_prefix("u+"))
        && let Some(c) = u32::from_str_radix(hex, 16).ok().and_then(char::from_u32) {
            return c.to_string();
        }
    let lower = name.to_ascii_lowercase();
    let code = TABLE
        .iter()
        .find(|(n, _)| *n == lower)
        .map(|(_, c)| *c)
        .unwrap_or(if is_url { 0xE71B } else { 0xE756 });
    char::from_u32(code).map(String::from).unwrap_or_default()
}

pub fn for_kind(kind: Kind) -> String {
    let code = match kind {
        Kind::Image => 0xE8B9,
        Kind::Video => 0xE714,
        Kind::Audio => 0xEC4F,
        Kind::Pdf | Kind::Text => 0xE8A5,
        Kind::Archive => 0xE7C3,
        Kind::Code => 0xE943,
        Kind::Folder => 0xE8B7,
        Kind::Other => 0xE7C3,
    };
    char::from_u32(code).map(String::from).unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn maps_names_codes_and_fallbacks() {
        assert_eq!(glyph("folder", false), "\u{E8B7}");
        assert_eq!(glyph(" Folder ", false), "\u{E8B7}");
        assert_eq!(glyph("U+E768", false), "\u{E768}");
        assert_eq!(glyph("nonsense", true), "\u{E71B}");
        assert_eq!(glyph("nonsense", false), "\u{E756}");
        assert_eq!(glyph("U+ZZZZ", true), "\u{E71B}");
    }
}
