"""Notchy for Windows: a floating dynamic island at the top of every monitor.

One frameless, always-on-top, transparent window per screen. Only the pill (and the open
panel) takes the mouse: the rest of the window is masked out, so clicks pass straight
through to whatever is underneath. Screens plugged in or removed while running get or
lose their notch; `position.screens` limits it to some monitors.
"""

from __future__ import annotations

import os
import signal
import sys
from pathlib import Path

import argparse
import getpass

from PySide6.QtCore import QByteArray, QObject, QRect, Qt, QTimer, QUrl, Slot
from PySide6.QtNetwork import QLocalServer, QLocalSocket
from PySide6.QtGui import QAction, QColor, QFontDatabase, QGuiApplication, QIcon, QPainter, QPixmap, QRegion, QScreen
from PySide6.QtQuick import QQuickView
from PySide6.QtWidgets import QApplication, QMenu, QSystemTrayIcon

from .backends import FocusTimer, Launcher, Media, Notes, System, Tabs, Volume
from .config import IS_WINDOWS, Config

HERE = Path(__file__).resolve().parent
PANEL_ROOM = 520  # below the top gap: the tallest panel plus its tab strip
MAX_WIDTH = 1320


class IslandWindow(QQuickView):
    """The notch on one screen."""

    def __init__(self, screen: QScreen, shared: dict[str, QObject]) -> None:
        super().__init__()
        self._screen_ref = screen
        self.setScreen(screen)
        self.setColor(QColor(0, 0, 0, 0))
        self.setFlags(Qt.WindowType.FramelessWindowHint
                      | Qt.WindowType.WindowStaysOnTopHint
                      | Qt.WindowType.Tool  # no taskbar button
                      | Qt.WindowType.NoDropShadowWindowHint)
        if not IS_WINDOWS and QGuiApplication.platformName() == "xcb":
            # X11 (and XWayland): keep tiling window managers from managing the overlay.
            self.setFlag(Qt.WindowType.BypassWindowManagerHint, True)
        self.setTitle("Notchy")
        self.setResizeMode(QQuickView.ResizeMode.SizeRootObjectToView)
        ctx = self.rootContext()
        for name, obj in shared.items():
            ctx.setContextProperty(name, obj)
        ctx.setContextProperty("islandWindow", self)
        ctx.setContextProperty("screenName", screen.name())
        ctx.setContextProperty("systemWallpaper", _system_wallpaper())
        self.setSource(QUrl.fromLocalFile(str(HERE / "qml" / "Main.qml")))
        if self.status() == QQuickView.Status.Error:
            for err in self.errors():
                print(f"notchy: {err.toString()}", file=sys.stderr)
            raise SystemExit(1)
        self.setMask(QRegion(0, 0, 1, 1))
        self.place()
        screen.geometryChanged.connect(self.place)
        shared["config"].optionsChanged.connect(self.place)  # type: ignore[attr-defined]

    @Slot()
    def place(self) -> None:
        """Size and place the window along the top of its screen, per `position.anchor`."""
        geo = self._screen_ref.geometry()
        config: Config = self.rootContext().contextProperty("config")
        anchor = config.get("position.anchor")
        width = min(geo.width(), MAX_WIDTH)
        if anchor == "left":
            x = geo.x()
        elif anchor == "right":
            x = geo.x() + geo.width() - width
        else:
            x = geo.x() + (geo.width() - width) // 2
        height = min(geo.height(), int(config.get("position.offsetY")) + PANEL_ROOM)
        self.setGeometry(QRect(x, geo.y(), width, height))

    @Slot(list)
    def setInputRegion(self, rects: list) -> None:
        """Called from QML with [[x, y, w, h], …]: the only parts that take the mouse."""
        region = QRegion()
        for r in rects:
            try:
                x, y, w, h = (int(round(float(v))) for v in r)
            except (TypeError, ValueError):
                continue
            if w > 0 and h > 0:
                region = region.united(QRegion(x, y, w, h))
        # An empty mask would mean "no mask" (the whole window): keep one pixel instead.
        self.setMask(region if not region.isEmpty() else QRegion(0, 0, 1, 1))

    @Slot()
    def activateForTyping(self) -> None:
        """A text field was clicked: take the keyboard (Tool windows don't on their own)."""
        self.requestActivate()


class Notchy(QObject):
    def __init__(self, app: QApplication) -> None:
        super().__init__()
        self.app = app
        self.config = Config(self)
        self.shared: dict[str, QObject] = {
            "config": self.config,
            "media": Media(self),
            "volume": Volume(self),
            "system": System(self),
            "focusTimer": FocusTimer(self.config, self),
            "notes": Notes(self),
            "launcher": Launcher(self),
            "tabs": Tabs(self.config, self),
        }
        self.windows: dict[str, IslandWindow] = {}
        app.screenAdded.connect(lambda _s: self.sync_screens())
        app.screenRemoved.connect(lambda _s: QTimer.singleShot(0, self.sync_screens))
        self.config.optionsChanged.connect(self.sync_screens)
        self.sync_screens()
        self.tray = self._make_tray()

    def wanted_screens(self) -> list[QScreen]:
        screens = QGuiApplication.screens()
        names = [n for n in self.config.get("position.screens") if isinstance(n, str)]
        picked = [s for s in screens if s.name() in names] if names else screens
        return picked or screens  # a typo must not hide the notch everywhere

    @Slot()
    def sync_screens(self) -> None:
        wanted = {s.name(): s for s in self.wanted_screens()}
        for name in list(self.windows):
            if name not in wanted:
                self.windows.pop(name).close()
        for name, screen in wanted.items():
            if name not in self.windows:
                win = IslandWindow(screen, self.shared)
                win.show()
                self.windows[name] = win

    def _make_tray(self) -> QSystemTrayIcon | None:
        if not QSystemTrayIcon.isSystemTrayAvailable():
            return None
        pix = QPixmap(64, 64)
        pix.fill(Qt.GlobalColor.transparent)
        p = QPainter(pix)
        p.setRenderHint(QPainter.RenderHint.Antialiasing)
        p.setBrush(QColor("#000000"))
        p.setPen(QColor("#5a5a5e"))
        p.drawRoundedRect(4, 20, 56, 24, 12, 12)
        p.end()
        tray = QSystemTrayIcon(QIcon(pix), self)
        tray.setToolTip("Notchy")
        menu = QMenu()
        settings = QAction("Settings", menu)
        settings.triggered.connect(lambda: self.open_tab("settings"))
        config_file = QAction("Open config.json", menu)
        config_file.triggered.connect(lambda: self.shared["launcher"].openPath(self.config.path))  # type: ignore[attr-defined]
        quit_action = QAction("Quit Notchy", menu)
        quit_action.triggered.connect(self.app.quit)
        menu.addAction(settings)
        menu.addAction(config_file)
        menu.addSeparator()
        menu.addAction(quit_action)
        tray.setContextMenu(menu)
        tray.activated.connect(lambda reason: self.open_tab("") if reason == QSystemTrayIcon.ActivationReason.Trigger else None)
        tray.show()
        self._tray_menu = menu  # keep a reference: Qt doesn't own it
        return tray

    def toggle(self) -> None:
        win = self._window_under_mouse()
        if win and win.rootObject():
            root = win.rootObject()
            if root.property("expanded"):
                root.close()
            else:
                root.openTab("")

    def _window_under_mouse(self) -> IslandWindow | None:
        from PySide6.QtGui import QCursor
        target = QGuiApplication.screenAt(QCursor.pos())
        win = self.windows.get(target.name()) if target else None
        return win or next(iter(self.windows.values()), None)

    def handle_command(self, command: str) -> None:
        """From a second launch: "open <tab>", "toggle" or "quit"."""
        verb, _, arg = command.strip().partition(" ")
        if verb == "open":
            self.open_tab(arg)
        elif verb == "toggle":
            self.toggle()
        elif verb == "quit":
            self.app.quit()

    def open_tab(self, tab: str) -> None:
        """Open the notch on the screen under the mouse (or the first one)."""
        win = self._window_under_mouse()
        if win and win.rootObject():
            win.rootObject().openTab(tab)

    def shutdown(self) -> None:
        self.shared["media"].shutdown()  # type: ignore[attr-defined]
        self.shared["notes"].flush()  # type: ignore[attr-defined]


def _system_wallpaper() -> str:
    """The desktop wallpaper, for the glass. Windows keeps a copy of the current one here."""
    if IS_WINDOWS:
        path = Path(os.environ.get("APPDATA", "")) / "Microsoft" / "Windows" / "Themes" / "TranscodedWallpaper"
        return str(path) if path.is_file() else ""
    return ""


def _load_fonts() -> None:
    # Bundled fonts (the release build ships Material Symbols here).
    fonts = HERE / "fonts"
    if fonts.is_dir():
        for f in fonts.iterdir():
            if f.suffix.lower() in (".ttf", ".otf"):
                QFontDatabase.addApplicationFont(str(f))


def _server_name() -> str:
    try:
        user = getpass.getuser()
    except Exception:
        user = "user"
    return f"notchy-{''.join(c for c in user if c.isalnum()) or 'user'}"


def _send_to_running(command: str) -> bool:
    """Hand a command to a Notchy that is already running. False if none is."""
    sock = QLocalSocket()
    sock.connectToServer(_server_name())
    if not sock.waitForConnected(400):
        return False
    sock.write(QByteArray(command.encode("utf-8")))
    sock.waitForBytesWritten(400)
    sock.disconnectFromServer()
    return True


def _listen(notchy: "Notchy") -> QLocalServer:
    server = QLocalServer(notchy)
    server.setSocketOptions(QLocalServer.SocketOption.UserAccessOption)  # only this user may talk to it
    if not server.listen(_server_name()):
        QLocalServer.removeServer(_server_name())  # left over from a crash
        server.listen(_server_name())

    def on_connection() -> None:
        sock = server.nextPendingConnection()
        if sock is None:
            return

        def read() -> None:
            data = bytes(sock.readAll().data()).decode("utf-8", "replace")[:200]
            for line in data.splitlines():
                notchy.handle_command(line)
        sock.readyRead.connect(read)
        sock.disconnected.connect(sock.deleteLater)
    server.newConnection.connect(on_connection)
    return server


def _parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(prog="notchy", description="A floating dynamic island.")
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--open", metavar="TAB", nargs="?", const="", help="open the notch (optionally on a tab: nook, notes, settings)")
    group.add_argument("--toggle", action="store_true", help="open or close the notch")
    group.add_argument("--quit", action="store_true", help="quit the running Notchy")
    return parser.parse_args(argv)


def main() -> int:
    args = _parse_args(sys.argv[1:])
    command = ("toggle" if args.toggle else "quit" if args.quit
               else f"open {args.open}" if args.open is not None else "")
    if IS_WINDOWS:
        os.environ.setdefault("QT_QUICK_CONTROLS_STYLE", "Basic")
    QGuiApplication.setHighDpiScaleFactorRoundingPolicy(Qt.HighDpiScaleFactorRoundingPolicy.PassThrough)
    app = QApplication(sys.argv[:1])
    app.setApplicationName("Notchy")
    # One Notchy per user: a second launch passes its command on and exits.
    if _send_to_running(command or "open"):
        return 0
    if args.quit:
        return 0
    app.setQuitOnLastWindowClosed(False)
    _load_fonts()
    notchy = Notchy(app)
    notchy.server = _listen(notchy)
    app.aboutToQuit.connect(notchy.shutdown)
    if command:
        QTimer.singleShot(600, lambda: notchy.handle_command(command))
    # Ctrl+C in a terminal quits cleanly (Qt otherwise swallows it until the next event).
    signal.signal(signal.SIGINT, lambda *_: app.quit())
    tick = QTimer(interval=500)
    tick.timeout.connect(lambda: None)
    tick.start()
    return app.exec()
