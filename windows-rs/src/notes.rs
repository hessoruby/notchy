use crate::config::write_atomic;
use serde::{Deserialize, Serialize};
use std::fs;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Todo {
    pub content: String,
    #[serde(default)]
    pub done: bool,
}

pub struct Notes {
    todo_path: PathBuf,
    note_path: PathBuf,
    pub todos: Vec<Todo>,
    pub note: String,
    note_dirty: bool,
}

const MAX_TODO_LEN: usize = 500;

impl Notes {
    pub fn open(dir: &Path) -> Notes {
        let todo_path = dir.join("todo.json");
        let note_path = dir.join("notes.txt");
        let todos = fs::read_to_string(&todo_path)
            .ok()
            .and_then(|t| serde_json::from_str::<Vec<serde_json::Value>>(&t).ok())
            .unwrap_or_default()
            .into_iter()
            .filter_map(|v| serde_json::from_value::<Todo>(v).ok())
            .filter(|t| !t.content.trim().is_empty())
            .collect();
        let note = fs::read_to_string(&note_path).unwrap_or_default();
        Notes { todo_path, note_path, todos, note, note_dirty: false }
    }

    fn save_todos(&self) {
        let text = serde_json::to_string_pretty(&self.todos).unwrap_or_else(|_| "[]".into());
        if let Err(err) = write_atomic(&self.todo_path, text.as_bytes()) {
            log::warn!("notes: can't save {} ({err})", self.todo_path.display());
        }
    }

    pub fn add(&mut self, content: &str) -> bool {
        let content = content.trim();
        if content.is_empty() {
            return false;
        }
        let content: String = content.chars().take(MAX_TODO_LEN).collect();
        self.todos.push(Todo { content, done: false });
        self.save_todos();
        true
    }

    pub fn toggle(&mut self, index: usize) {
        if let Some(t) = self.todos.get_mut(index) {
            t.done = !t.done;
            self.save_todos();
        }
    }

    pub fn remove(&mut self, index: usize) {
        if index < self.todos.len() {
            self.todos.remove(index);
            self.save_todos();
        }
    }

    pub fn clear_done(&mut self) {
        self.todos.retain(|t| !t.done);
        self.save_todos();
    }

    pub fn set_note(&mut self, text: &str) {
        if text != self.note {
            self.note = text.to_owned();
            self.note_dirty = true;
        }
    }

    pub fn flush(&mut self) {
        if self.note_dirty {
            if let Err(err) = write_atomic(&self.note_path, self.note.as_bytes()) {
                log::warn!("notes: can't save {} ({err})", self.note_path.display());
            }
            self.note_dirty = false;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn todos_and_note_persist() {
        let dir = std::env::temp_dir().join(format!("notchy-notes-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        let mut n = Notes::open(&dir);
        assert!(!n.add("   "));
        assert!(n.add("buy milk"));
        n.add("ship v0.2");
        n.toggle(0);
        n.set_note("hello");
        n.flush();
        let n2 = Notes::open(&dir);
        assert_eq!(n2.todos.len(), 2);
        assert!(n2.todos[0].done);
        assert_eq!(n2.note, "hello");
        let mut n3 = n2;
        n3.clear_done();
        assert_eq!(n3.todos, vec![Todo { content: "ship v0.2".into(), done: false }]);
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn junk_file_is_ignored() {
        let dir = std::env::temp_dir().join(format!("notchy-notes-junk-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        fs::write(dir.join("todo.json"), r#"[{"content": ""}, 5, {"content": "ok", "done": true}]"#).unwrap();
        let n = Notes::open(&dir);
        assert_eq!(n.todos, vec![Todo { content: "ok".into(), done: true }]);
        let _ = fs::remove_dir_all(&dir);
    }
}
