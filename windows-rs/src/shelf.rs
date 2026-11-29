use crate::config::write_atomic;
use std::fs;
use std::path::{Path, PathBuf};

pub const MAX_FILES: usize = 40;

pub struct Shelf {
    path: PathBuf,
    pub files: Vec<PathBuf>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Kind {
    Image,
    Video,
    Audio,
    Pdf,
    Archive,
    Text,
    Code,
    Folder,
    Other,
}

pub fn kind_of(path: &Path) -> Kind {
    if path.is_dir() {
        return Kind::Folder;
    }
    let ext = path.extension().and_then(|e| e.to_str()).unwrap_or("").to_ascii_lowercase();
    match ext.as_str() {
        "png" | "jpg" | "jpeg" | "gif" | "webp" | "bmp" | "svg" | "avif" | "heic" => Kind::Image,
        "mp4" | "mkv" | "webm" | "mov" | "avi" | "wmv" => Kind::Video,
        "mp3" | "flac" | "wav" | "ogg" | "m4a" | "opus" | "aac" | "wma" => Kind::Audio,
        "pdf" => Kind::Pdf,
        "zip" | "tar" | "gz" | "xz" | "7z" | "rar" | "zst" => Kind::Archive,
        "doc" | "docx" | "odt" | "txt" | "md" | "rtf" | "xlsx" | "pptx" | "csv" => Kind::Text,
        "js" | "ts" | "py" | "rs" | "go" | "java" | "c" | "cpp" | "h" | "cs" | "sh" | "ps1" | "json" | "html" | "css"
        | "toml" | "yaml" | "yml" => Kind::Code,
        _ => Kind::Other,
    }
}

impl Shelf {
    pub fn open(dir: &Path) -> Shelf {
        let path = dir.join("shelf.json");
        let files: Vec<PathBuf> = fs::read_to_string(&path)
            .ok()
            .and_then(|t| serde_json::from_str::<Vec<String>>(&t).ok())
            .unwrap_or_default()
            .into_iter()
            .map(PathBuf::from)
            .filter(|p| p.exists())
            .take(MAX_FILES)
            .collect();
        Shelf { path, files }
    }

    fn save(&self) {
        let list: Vec<String> = self.files.iter().map(|p| p.to_string_lossy().into_owned()).collect();
        let text = serde_json::to_string_pretty(&list).unwrap_or_else(|_| "[]".into());
        if let Err(err) = write_atomic(&self.path, text.as_bytes()) {
            log::warn!("shelf: can't save {} ({err})", self.path.display());
        }
    }

    pub fn add(&mut self, paths: &[PathBuf]) -> usize {
        let mut added = 0;
        for p in paths {
            if !p.exists() || self.files.contains(p) {
                continue;
            }
            self.files.insert(0, p.clone());
            added += 1;
        }
        self.files.truncate(MAX_FILES);
        if added > 0 {
            self.save();
        }
        added
    }

    pub fn remove(&mut self, index: usize) {
        if index < self.files.len() {
            self.files.remove(index);
            self.save();
        }
    }

    pub fn clear(&mut self) {
        self.files.clear();
        self.save();
    }

    pub fn prune(&mut self) -> bool {
        let before = self.files.len();
        self.files.retain(|p| p.exists());
        let changed = self.files.len() != before;
        if changed {
            self.save();
        }
        changed
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn add_dedupes_newest_first_and_prunes() {
        let dir = std::env::temp_dir().join(format!("notchy-shelf-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        let a = dir.join("a.pdf");
        let b = dir.join("b.png");
        fs::write(&a, "a").unwrap();
        fs::write(&b, "b").unwrap();
        let mut s = Shelf::open(&dir);
        assert_eq!(s.add(&[a.clone(), b.clone(), a.clone(), dir.join("missing.txt")]), 2);
        assert_eq!(s.files, vec![b.clone(), a.clone()]);
        fs::remove_file(&a).unwrap();
        assert!(s.prune());
        assert_eq!(Shelf::open(&dir).files, vec![b.clone()]);
        assert_eq!(kind_of(&b), Kind::Image);
        assert_eq!(kind_of(Path::new("x.RS")), Kind::Code);
        let _ = fs::remove_dir_all(&dir);
    }
}
