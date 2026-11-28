"""Notchy settings: one JSON file, the same layout as the Linux version.

Windows:  %APPDATA%\\notchy\\config.json
Linux:    $XDG_CONFIG_HOME/notchy/config.json   (override with NOTCHY_CONFIG_DIR)

Missing keys get the defaults below and the file is written back with every key, so it
doubles as documentation. Edits to the file apply live; so do changes from the Settings tab.
Keys only the Linux version uses are kept untouched.
"""

from __future__ import annotations

import copy
import json
import os
import sys
from pathlib import Path
from typing import Any

from PySide6.QtCore import Property, QFileSystemWatcher, QObject, QTimer, Signal, Slot

IS_WINDOWS = sys.platform == "win32"


def config_dir() -> Path:
    override = os.environ.get("NOTCHY_CONFIG_DIR")
    if override:
        return Path(override)
    if IS_WINDOWS:
        return Path(os.environ.get("APPDATA", Path.home() / "AppData" / "Roaming")) / "notchy"
    return Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config")) / "notchy"


def data_dir() -> Path:
    """Notes and to-dos. Next to the config on Windows, XDG state dir on Linux."""
    override = os.environ.get("NOTCHY_DATA_DIR")
    if override:
        return Path(override)
    if IS_WINDOWS:
        return config_dir() / "data"
    return Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local" / "state")) / "notchy" / "user"


def _default_links() -> list[dict[str, str]]:
    if IS_WINDOWS:
        return [
            {"name": "Files", "icon": "folder", "command": 'explorer "%USERPROFILE%"'},
            {"name": "Downloads", "icon": "download", "command": 'explorer "%USERPROFILE%\\Downloads"'},
            {"name": "Terminal", "icon": "terminal", "command": "wt"},
            {"name": "Web", "icon": "public", "url": "https://duckduckgo.com"},
        ]
    return [
        {"name": "Files", "icon": "folder", "command": 'xdg-open "$HOME"'},
        {"name": "Downloads", "icon": "download", "command": 'xdg-open "${XDG_DOWNLOAD_DIR:-$HOME/Downloads}"'},
        {"name": "Terminal", "icon": "terminal", "command": "${TERMINAL:-xterm}"},
        {"name": "Web", "icon": "public", "url": "https://duckduckgo.com"},
    ]


DEFAULTS: dict[str, Any] = {
    "position": {"anchor": "center", "offsetY": 6, "marginX": 16, "screens": [], "tucked": False},
    "appearance": {
        "pillHeight": 34,
        "idleWidth": 196,
        "pillRadius": 17,
        "expandedRadius": 28,
        "background": "#000000",
        "activityLine": False,
        "glass": True,
        "wallpaperPath": "",
        "fontFamily": "",
        "iconFont": "Material Symbols Rounded",
        "accent": "#0a84ff",
    },
    "behavior": {
        "openOnHover": True,
        "hoverOpenDelay": 160,
        "closeDelay": 380,
        "hideInFullscreen": True,
        "gestures": True,
    },
    "tabs": ["nook", "music", "calendar", "tray", "notes", "mirror", "settings"],
    "notifications": {"enabled": False, "timeout": 6000, "width": 420, "showOverFullscreen": False},
    "activities": {
        "volume": True,
        "brightness": True,
        "bluetooth": True,
        "charging": True,
        "downloads": True,
        "jobs": True,
        "recording": True,
        "privacyDots": True,
        "calendar": True,
        "network": True,
        "battery": True,
        "media": True,
    },
    "battery": {"low": 20, "critical": 10},
    "network": {"ignoreInterfaces": ["tailscale", "zt"]},
    "media": {"filterDuplicatePlayers": True, "lyricsInPill": False},
    "timer": {"focus": 1500, "breakTime": 300, "longBreak": 900, "cyclesBeforeLongBreak": 4},
    "phone": {"enabled": True},
    "links": _default_links(),
    "windows": {"startWithWindows": False},
}

# Value checks for the keys the app reads, so a hand-edited file can't crash it.
_INT_RANGES: dict[str, tuple[int, int]] = {
    "position.offsetY": (0, 400),
    "position.marginX": (0, 2000),
    "appearance.pillHeight": (24, 56),
    "appearance.idleWidth": (60, 800),
    "appearance.expandedRadius": (0, 64),
    "appearance.pillRadius": (0, 28),
    "behavior.hoverOpenDelay": (0, 5000),
    "behavior.closeDelay": (0, 10000),
    "battery.low": (1, 100),
    "battery.critical": (1, 100),
    "timer.focus": (60, 6 * 3600),
    "timer.breakTime": (60, 3 * 3600),
    "timer.longBreak": (60, 3 * 3600),
    "timer.cyclesBeforeLongBreak": (1, 24),
}


def _merge(defaults: Any, value: Any) -> Any:
    """Defaults filled in under `value`, keeping unknown keys. Wrong types fall back to the default."""
    if isinstance(defaults, dict):
        if not isinstance(value, dict):
            return copy.deepcopy(defaults)
        out = {k: v for k, v in value.items() if k not in defaults}
        for k, d in defaults.items():
            out[k] = _merge(d, value[k]) if k in value else copy.deepcopy(d)
        return out
    if isinstance(defaults, bool):
        return value if isinstance(value, bool) else defaults
    if isinstance(defaults, (int, float)):
        return value if isinstance(value, (int, float)) and not isinstance(value, bool) else defaults
    if isinstance(defaults, str):
        return value if isinstance(value, str) else defaults
    if isinstance(defaults, list):
        return value if isinstance(value, list) else copy.deepcopy(defaults)
    return value


def _clamp(options: dict[str, Any]) -> dict[str, Any]:
    for path, (lo, hi) in _INT_RANGES.items():
        section, key = path.split(".")
        options[section][key] = int(max(lo, min(hi, options[section][key])))
    if options["position"]["anchor"] not in ("left", "center", "right"):
        options["position"]["anchor"] = "center"
    options["links"] = [
        link for link in options["links"]
        if isinstance(link, dict) and (isinstance(link.get("url"), str) or isinstance(link.get("command"), str))
    ][:4]
    options["tabs"] = [t for t in options["tabs"] if isinstance(t, str)]
    return options


def normalize(raw: Any) -> dict[str, Any]:
    return _clamp(_merge(DEFAULTS, raw))


class Config(QObject):
    """The settings as a live QML object: `config.options` and `config.set("a.b", value)`."""

    optionsChanged = Signal()

    def __init__(self, parent: QObject | None = None) -> None:
        super().__init__(parent)
        self._dir = config_dir()
        self._path = self._dir / "config.json"
        self._options: dict[str, Any] = normalize({})
        self._last_written = ""
        self._watcher = QFileSystemWatcher(self)
        self._watcher.fileChanged.connect(self._on_file_changed)
        self._watcher.directoryChanged.connect(self._on_file_changed)
        self._save_timer = QTimer(self, singleShot=True, interval=150)
        self._save_timer.timeout.connect(self._write)
        self._reload_timer = QTimer(self, singleShot=True, interval=80)
        self._reload_timer.timeout.connect(self._load)
        self._load()

    # ── File ──
    def _load(self) -> None:
        raw: Any = {}
        try:
            text = self._path.read_text(encoding="utf-8")
            if text == self._last_written:
                self._watch()
                return
            raw = json.loads(text)
        except FileNotFoundError:
            raw = {}
        except (OSError, ValueError) as err:
            # A half-saved or broken file: keep the current settings and say why.
            print(f"notchy: ignoring {self._path}: {err}", file=sys.stderr)
            self._watch()
            return
        merged = normalize(raw)
        changed = merged != self._options
        self._options = merged
        if merged != raw:
            self._write()  # add missing keys / drop bad values
        self._watch()
        if changed:
            self.optionsChanged.emit()

    def _write(self) -> None:
        self._dir.mkdir(parents=True, exist_ok=True)
        if not IS_WINDOWS:
            os.chmod(self._dir, 0o700)
        text = json.dumps(self._options, indent=4, ensure_ascii=False) + "\n"
        tmp = self._path.with_suffix(".json.tmp")
        tmp.write_text(text, encoding="utf-8")
        os.replace(tmp, self._path)  # atomic: an editor never sees a half-written file
        self._last_written = text
        self._watch()

    def _watch(self) -> None:
        # Atomic saves replace the file, which drops it from the watcher: add it back.
        if self._path.exists() and str(self._path) not in self._watcher.files():
            self._watcher.addPath(str(self._path))
        if self._dir.exists() and str(self._dir) not in self._watcher.directories():
            self._watcher.addPath(str(self._dir))

    def _on_file_changed(self, _path: str) -> None:
        self._reload_timer.start()

    # ── QML ──
    @Property("QVariantMap", notify=optionsChanged)
    def options(self) -> dict[str, Any]:
        return self._options

    @Property(str, constant=True)
    def path(self) -> str:
        return str(self._path)

    @Property(str, constant=True)
    def dataPath(self) -> str:
        return str(data_dir())

    @Slot(str, "QVariant")
    def set(self, path: str, value: Any) -> None:
        """Set one option by dotted path, e.g. set("position.anchor", "left")."""
        keys = path.split(".")
        candidate = copy.deepcopy(self._options)
        node = candidate
        for key in keys[:-1]:
            if not isinstance(node.get(key), dict):
                return
            node = node[key]
        if hasattr(value, "toVariant"):  # QJSValue from QML
            value = value.toVariant()
        node[keys[-1]] = value
        candidate = normalize(candidate)
        if candidate == self._options:
            return
        self._options = candidate
        self.optionsChanged.emit()
        self._save_timer.start()

    def get(self, path: str) -> Any:
        node: Any = self._options
        for key in path.split("."):
            node = node[key]
        return node
