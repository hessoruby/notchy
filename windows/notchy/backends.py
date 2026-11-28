"""What the notch shows: media, volume, battery, CPU, focus timer, notes and to-dos.

Each source has a Windows implementation and a Linux one (playerctl / wpctl), so the same
app also runs on an X11 or XWayland desktop for development. A missing source just reports
"unavailable"; nothing here may raise into Qt.
"""

from __future__ import annotations

import asyncio
import base64
import json
import os
import shutil
import subprocess
import sys
import threading
import time
from pathlib import Path
from typing import Any

import psutil
from PySide6.QtCore import Property, QObject, QTimer, QUrl, Signal, Slot
from PySide6.QtGui import QDesktopServices

from .config import IS_WINDOWS, Config, data_dir

_NO_WINDOW = 0x08000000 if IS_WINDOWS else 0  # CREATE_NO_WINDOW: no console flashing up


def _run(args: list[str], timeout: float = 1.5) -> str:
    try:
        return subprocess.run(args, capture_output=True, text=True, timeout=timeout,
                              creationflags=_NO_WINDOW).stdout
    except (OSError, subprocess.SubprocessError):
        return ""


# ─────────────────────────────── Media ───────────────────────────────

class Media(QObject):
    """Now playing. Windows: the system media session (GSMTC). Linux: playerctl."""

    changed = Signal()

    def __init__(self, parent: QObject | None = None) -> None:
        super().__init__(parent)
        self._state: dict[str, Any] = {"title": "", "artist": "", "playing": False,
                                       "position": 0.0, "length": 0.0, "art": ""}
        self._lock = threading.Lock()
        self._pending: dict[str, Any] | None = None
        self._commands: list[str] = []
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._worker, name="notchy-media", daemon=True)
        self._thread.start()
        # Results come back from the worker thread; hand them to Qt on the GUI thread.
        self._pump = QTimer(self, interval=250)
        self._pump.timeout.connect(self._apply)
        self._pump.start()

    def shutdown(self) -> None:
        self._stop.set()

    def _apply(self) -> None:
        with self._lock:
            pending, self._pending = self._pending, None
        if pending is not None and pending != self._state:
            self._state = pending
            self.changed.emit()

    def _publish(self, state: dict[str, Any]) -> None:
        with self._lock:
            self._pending = state

    def _take_commands(self) -> list[str]:
        with self._lock:
            cmds, self._commands = self._commands, []
        return cmds

    def _worker(self) -> None:
        if IS_WINDOWS:
            try:
                asyncio.run(self._windows_loop())
            except Exception as err:  # winrt missing or the session API failed
                print(f"notchy: media unavailable: {err}", file=sys.stderr)
        elif shutil.which("playerctl"):
            self._playerctl_loop()

    # Windows: Global System Media Transport Controls.
    async def _windows_loop(self) -> None:
        from winrt.windows.media.control import (  # type: ignore[import-not-found]
            GlobalSystemMediaTransportControlsSessionManager as Manager,
        )
        manager = await Manager.request_async()
        last_track = None
        art = ""
        while not self._stop.is_set():
            session = manager.get_current_session()
            if session is None:
                self._publish({**self._empty()})
                self._take_commands()
                await asyncio.sleep(1.0)
                continue
            for cmd in self._take_commands():
                if cmd == "toggle":
                    await session.try_toggle_play_pause_async()
                elif cmd == "next":
                    await session.try_skip_next_async()
                elif cmd == "previous":
                    await session.try_skip_previous_async()
            props = await session.try_get_media_properties_async()
            info = session.get_playback_info()
            timeline = session.get_timeline_properties()
            track = (props.title, props.artist)
            if track != last_track:
                last_track = track
                art = await self._windows_art(props)
            self._publish({
                "title": props.title or "",
                "artist": props.artist or "",
                "playing": int(info.playback_status) == 4,  # Playing
                "position": timeline.position.total_seconds(),
                "length": timeline.end_time.total_seconds(),
                "art": art,
            })
            await asyncio.sleep(0.5)

    @staticmethod
    async def _windows_art(props: Any) -> str:
        """Cover art as a data: URL, or "" if the player gives none."""
        try:
            from winrt.windows.storage.streams import DataReader  # type: ignore[import-not-found]
            if props.thumbnail is None:
                return ""
            stream = await props.thumbnail.open_read_async()
            size = int(stream.size)
            if size <= 0 or size > 8 * 1024 * 1024:
                return ""
            reader = DataReader(stream)
            await reader.load_async(size)
            buf = bytearray(size)
            reader.read_bytes(buf)
            return "data:image/png;base64," + base64.b64encode(bytes(buf)).decode("ascii")
        except Exception:
            return ""

    # Linux: playerctl (MPRIS), for running this build on a Linux desktop.
    def _playerctl_loop(self) -> None:
        fmt = "{{status}}\t{{xesam:title}}\t{{xesam:artist}}\t{{position}}\t{{mpris:length}}\t{{mpris:artUrl}}"
        while not self._stop.is_set():
            for cmd in self._take_commands():
                _run(["playerctl", {"toggle": "play-pause", "next": "next", "previous": "previous"}[cmd]])
            out = _run(["playerctl", "metadata", "--format", fmt]).strip()
            parts = out.split("\t")
            if len(parts) == 6 and parts[1]:
                art = parts[5] if parts[5].startswith(("file://", "https://", "http://")) else ""
                self._publish({
                    "title": parts[1], "artist": parts[2], "playing": parts[0] == "Playing",
                    "position": int(parts[3] or 0) / 1e6, "length": int(parts[4] or 0) / 1e6, "art": art,
                })
            else:
                self._publish(self._empty())
            self._stop.wait(0.7)

    @staticmethod
    def _empty() -> dict[str, Any]:
        return {"title": "", "artist": "", "playing": False, "position": 0.0, "length": 0.0, "art": ""}

    def _queue(self, cmd: str) -> None:
        with self._lock:
            self._commands.append(cmd)

    @Slot()
    def toggle(self) -> None: self._queue("toggle")

    @Slot()
    def next(self) -> None: self._queue("next")

    @Slot()
    def previous(self) -> None: self._queue("previous")

    title = Property(str, lambda s: s._state["title"], notify=changed)
    artist = Property(str, lambda s: s._state["artist"], notify=changed)
    playing = Property(bool, lambda s: s._state["playing"], notify=changed)
    position = Property(float, lambda s: s._state["position"], notify=changed)
    length = Property(float, lambda s: s._state["length"], notify=changed)
    art = Property(str, lambda s: s._state["art"], notify=changed)


# ─────────────────────────────── Volume ───────────────────────────────

class Volume(QObject):
    """Speaker volume, polled. Windows: Core Audio (pycaw). Linux: wpctl."""

    changed = Signal()

    def __init__(self, parent: QObject | None = None) -> None:
        super().__init__(parent)
        self._level = 0.0
        self._muted = False
        self._available = False
        self._endpoint: Any = None
        if IS_WINDOWS:
            self._endpoint = self._open_windows_endpoint()
        self._timer = QTimer(self, interval=300 if IS_WINDOWS else 600)
        self._timer.timeout.connect(self._poll)
        self._timer.start()
        self._poll()

    @staticmethod
    def _open_windows_endpoint() -> Any:
        try:
            from ctypes import POINTER, cast
            from comtypes import CLSCTX_ALL  # type: ignore[import-not-found]
            from pycaw.pycaw import AudioUtilities, IAudioEndpointVolume  # type: ignore[import-not-found]
            speakers = AudioUtilities.GetSpeakers()
            iface = speakers.Activate(IAudioEndpointVolume._iid_, CLSCTX_ALL, None)
            return cast(iface, POINTER(IAudioEndpointVolume))
        except Exception as err:
            print(f"notchy: volume unavailable: {err}", file=sys.stderr)
            return None

    def _poll(self) -> None:
        level, muted, ok = self._level, self._muted, False
        if self._endpoint is not None:
            try:
                level = float(self._endpoint.GetMasterVolumeLevelScalar())
                muted = bool(self._endpoint.GetMute())
                ok = True
            except Exception:
                ok = False
        elif not IS_WINDOWS and shutil.which("wpctl"):
            out = _run(["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"], timeout=1).split()
            if len(out) >= 2:
                try:
                    level, muted, ok = float(out[1]), "[MUTED]" in out, True
                except ValueError:
                    ok = False
        level = round(level, 3)
        if (level, muted, ok) != (self._level, self._muted, self._available):
            self._level, self._muted, self._available = level, muted, ok
            self.changed.emit()

    level = Property(float, lambda s: s._level, notify=changed)
    muted = Property(bool, lambda s: s._muted, notify=changed)
    available = Property(bool, lambda s: s._available, notify=changed)


# ─────────────────────────────── System ───────────────────────────────

class System(QObject):
    """Battery, CPU and memory, from psutil (every platform)."""

    changed = Signal()

    def __init__(self, parent: QObject | None = None) -> None:
        super().__init__(parent)
        self._battery: dict[str, Any] = {"available": False, "percent": 1.0, "charging": False}
        self._cpu = 0.0
        self._memory = 0.0
        self._history: list[float] = []
        psutil.cpu_percent(None)  # first call primes the counter
        self._timer = QTimer(self, interval=2000)
        self._timer.timeout.connect(self._poll)
        self._timer.start()
        self._poll()

    def _poll(self) -> None:
        try:
            bat = psutil.sensors_battery()
        except Exception:
            bat = None
        self._battery = ({"available": True, "percent": max(0.0, min(1.0, bat.percent / 100)),
                          "charging": bool(bat.power_plugged)} if bat is not None
                         else {"available": False, "percent": 1.0, "charging": False})
        self._cpu = psutil.cpu_percent(None) / 100
        self._memory = psutil.virtual_memory().percent / 100
        self._history = (self._history + [self._cpu])[-30:]
        self.changed.emit()

    batteryAvailable = Property(bool, lambda s: s._battery["available"], notify=changed)
    batteryPercent = Property(float, lambda s: s._battery["percent"], notify=changed)
    charging = Property(bool, lambda s: s._battery["charging"], notify=changed)
    cpu = Property(float, lambda s: s._cpu, notify=changed)
    memory = Property(float, lambda s: s._memory, notify=changed)
    cpuHistory = Property("QVariantList", lambda s: s._history, notify=changed)


# ─────────────────────────────── Focus timer ───────────────────────────────

class FocusTimer(QObject):
    """Pomodoro, shared by every monitor's notch. Lengths come from the `timer` config section."""

    changed = Signal()
    lapFinished = Signal(str)  # "focus" or "break"

    def __init__(self, config: Config, parent: QObject | None = None) -> None:
        super().__init__(parent)
        self._config = config
        self._running = False
        self._on_break = False
        self._cycle = 0
        self._left = self._lap_length()
        self._lap_end = 0.0
        self._tick = QTimer(self, interval=250)
        self._tick.timeout.connect(self._update)
        config.optionsChanged.connect(self._config_changed)

    def _t(self, key: str) -> int:
        return int(self._config.get(f"timer.{key}"))

    def _long_break(self) -> bool:
        return self._on_break and self._cycle + 1 >= self._t("cyclesBeforeLongBreak")

    def _lap_length(self) -> int:
        if not self._on_break:
            return self._t("focus")
        return self._t("longBreak") if self._long_break() else self._t("breakTime")

    def _config_changed(self) -> None:
        if not self._running and not self._on_break:
            self._left = self._lap_length()
            self.changed.emit()

    def _update(self) -> None:
        left = max(0, round(self._lap_end - time.monotonic()))
        if left <= 0:
            finished = "break" if self._on_break else "focus"
            if self._on_break:
                self._cycle = (self._cycle + 1) % self._t("cyclesBeforeLongBreak")
            self._on_break = not self._on_break
            self._lap_end = time.monotonic() + self._lap_length()
            left = self._lap_length()
            self.lapFinished.emit(finished)
        if left != self._left:
            self._left = left
        self.changed.emit()

    @Slot()
    def toggle(self) -> None:
        self._running = not self._running
        if self._running:
            self._lap_end = time.monotonic() + self._left
            self._tick.start()
        else:
            self._tick.stop()
        self.changed.emit()

    @Slot()
    def reset(self) -> None:
        self._tick.stop()
        self._running = False
        self._on_break = False
        self._cycle = 0
        self._left = self._lap_length()
        self.changed.emit()

    running = Property(bool, lambda s: s._running, notify=changed)
    onBreak = Property(bool, lambda s: s._on_break, notify=changed)
    secondsLeft = Property(int, lambda s: s._left, notify=changed)
    lapLength = Property(int, lambda s: s._lap_length(), notify=changed)


# ─────────────────────────────── Notes and to-dos ───────────────────────────────

class Notes(QObject):
    """A to-do list and a scratch note, saved as you type (same files as the Linux version)."""

    changed = Signal()

    def __init__(self, parent: QObject | None = None) -> None:
        super().__init__(parent)
        self._dir = data_dir()
        self._todo_path = self._dir / "todo.json"
        self._note_path = self._dir / "notes.txt"
        self._todos: list[dict[str, Any]] = self._read_todos()
        try:
            self._note = self._note_path.read_text(encoding="utf-8")
        except OSError:
            self._note = ""
        self._note_save = QTimer(self, singleShot=True, interval=600)
        self._note_save.timeout.connect(lambda: self._save(self._note_path, self._note))

    def _read_todos(self) -> list[dict[str, Any]]:
        try:
            raw = json.loads(self._todo_path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return []
        if not isinstance(raw, list):
            return []
        return [{"content": str(t.get("content", "")), "done": bool(t.get("done", False))}
                for t in raw if isinstance(t, dict) and str(t.get("content", "")).strip()]

    def _save(self, path: Path, text: str) -> None:
        try:
            self._dir.mkdir(parents=True, exist_ok=True)
            if not IS_WINDOWS:
                os.chmod(self._dir, 0o700)  # private: only you may read your notes (Windows: per-user AppData)
            tmp = path.with_suffix(path.suffix + ".tmp")
            tmp.write_text(text, encoding="utf-8")
            os.replace(tmp, path)
        except OSError as err:
            print(f"notchy: could not save {path}: {err}", file=sys.stderr)

    def _save_todos(self) -> None:
        self._save(self._todo_path, json.dumps(self._todos, indent=2, ensure_ascii=False))
        self.changed.emit()

    @Slot(str)
    def add(self, content: str) -> None:
        content = content.strip()
        if content:
            self._todos.append({"content": content[:500], "done": False})
            self._save_todos()

    @Slot(int)
    def toggleDone(self, index: int) -> None:
        if 0 <= index < len(self._todos):
            self._todos[index]["done"] = not self._todos[index]["done"]
            self._save_todos()

    @Slot(int)
    def remove(self, index: int) -> None:
        if 0 <= index < len(self._todos):
            del self._todos[index]
            self._save_todos()

    @Slot()
    def clearDone(self) -> None:
        self._todos = [t for t in self._todos if not t["done"]]
        self._save_todos()

    def _set_note(self, text: str) -> None:
        if text != self._note:
            self._note = text
            self._note_save.start()
            self.changed.emit()

    def flush(self) -> None:
        if self._note_save.isActive():
            self._note_save.stop()
            self._save(self._note_path, self._note)

    todos = Property("QVariantList", lambda s: s._todos, notify=changed)
    note = Property(str, lambda s: s._note, _set_note, notify=changed)


# ─────────────────────────────── Launching and autostart ───────────────────────────────

class Launcher(QObject):
    """Runs Nook shortcuts and handles 'start with the computer'."""

    autostartChanged = Signal()

    @Slot("QVariant")
    def launch(self, link: Any) -> None:
        if hasattr(link, "toVariant"):
            link = link.toVariant()
        if not isinstance(link, dict):
            return
        url = str(link.get("url") or "").strip()
        command = str(link.get("command") or "").strip()
        if url:
            QDesktopServices.openUrl(QUrl(url))
        elif command:
            # Your own config, run with your rights, detached so it outlives Notchy.
            try:
                if IS_WINDOWS:
                    subprocess.Popen(command, shell=True, creationflags=_NO_WINDOW | 0x00000008)  # DETACHED_PROCESS
                else:
                    subprocess.Popen(["sh", "-c", command], start_new_session=True,
                                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            except OSError as err:
                print(f"notchy: could not run {command!r}: {err}", file=sys.stderr)

    @Slot(str)
    def openPath(self, path: str) -> None:
        QDesktopServices.openUrl(QUrl.fromLocalFile(path))

    # Start with Windows (HKCU Run key) / with the desktop session (XDG autostart).
    @staticmethod
    def _command() -> str:
        if getattr(sys, "frozen", False):  # the packaged .exe
            return f'"{sys.executable}"'
        return f'"{sys.executable}" -m notchy'

    @staticmethod
    def _desktop_file() -> Path:
        base = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config"))
        return base / "autostart" / "notchy.desktop"

    def _get_autostart(self) -> bool:
        if IS_WINDOWS:
            import winreg
            try:
                with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\Microsoft\Windows\CurrentVersion\Run") as key:
                    winreg.QueryValueEx(key, "Notchy")
                    return True
            except OSError:
                return False
        return self._desktop_file().exists()

    def _set_autostart(self, on: bool) -> None:
        try:
            if IS_WINDOWS:
                import winreg
                with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\Microsoft\Windows\CurrentVersion\Run",
                                    0, winreg.KEY_SET_VALUE) as key:
                    if on:
                        winreg.SetValueEx(key, "Notchy", 0, winreg.REG_SZ, self._command())
                    else:
                        try:
                            winreg.DeleteValue(key, "Notchy")
                        except FileNotFoundError:
                            pass
            else:
                path = self._desktop_file()
                if on:
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_text("[Desktop Entry]\nType=Application\nName=Notchy\n"
                                    f"Exec={self._command()}\nX-GNOME-Autostart-enabled=true\n", encoding="utf-8")
                else:
                    path.unlink(missing_ok=True)
        except OSError as err:
            print(f"notchy: could not change autostart: {err}", file=sys.stderr)
        self.autostartChanged.emit()

    autostart = Property(bool, _get_autostart, _set_autostart, notify=autostartChanged)

    @Property(bool, constant=True)
    def isWindows(self) -> bool:
        return IS_WINDOWS


# ─────────────────────────────── Tabs ───────────────────────────────

class Tabs(QObject):
    """The tabs this build has, and which `tabs` in the config shows, in order.

    The config is shared in shape with the Linux version, whose extra tab names (music,
    calendar…) are kept in the list untouched when you change tabs here.
    """

    changed = Signal()
    ALL = [
        {"id": "nook", "icon": "home", "label": "Nook"},
        {"id": "notes", "icon": "checklist", "label": "Notes"},
        {"id": "settings", "icon": "tune", "label": "Settings"},
    ]

    def __init__(self, config: Config, parent: QObject | None = None) -> None:
        super().__init__(parent)
        self._config = config
        config.optionsChanged.connect(self.changed)

    def _known(self) -> set[str]:
        return {t["id"] for t in self.ALL}

    def _shown_ids(self) -> list[str]:
        ids: list[str] = []
        for t in self._config.get("tabs"):
            if t in self._known() and t not in ids:
                ids.append(t)
        return ids or [t["id"] for t in self.ALL]

    def _save(self, ids: list[str]) -> None:
        others = [t for t in self._config.get("tabs") if t not in self._known()]
        self._config.set("tabs", ids + others)

    @Slot(str)
    def toggle(self, tab: str) -> None:
        ids = self._shown_ids()
        if tab in ids:
            if len(ids) == 1:
                return  # the panel can't be empty
            ids.remove(tab)
        elif tab in self._known():
            ids.append(tab)
        self._save(ids)

    @Slot(str, int)
    def move(self, tab: str, delta: int) -> None:
        ids = self._shown_ids()
        if tab not in ids:
            return
        i = ids.index(tab)
        j = i + delta
        if 0 <= j < len(ids):
            ids.insert(j, ids.pop(i))
            self._save(ids)

    all = Property("QVariantList", lambda s: s.ALL, constant=True)
    shownIds = Property("QVariantList", _shown_ids, notify=changed)
    shown = Property("QVariantList", lambda s: [next(t for t in s.ALL if t["id"] == i) for i in s._shown_ids()], notify=changed)
