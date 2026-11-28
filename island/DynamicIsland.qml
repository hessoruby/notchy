pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Notifications
import Quickshell.Wayland
import Quickshell.Widgets
import qs.services
import qs.common
import qs.common.functions
import qs.common.widgets

/**
 * Notchy: a floating dynamic island at the top of the screen. It sits above any bar and
 * reserves no space.
 * Closed, it is a black pill showing one live activity (screen recording, the next calendar
 * event, a running job or download, focus timer, or media with its lyric line) and pop-up
 * events such as volume, notifications, low battery and Wi-Fi/VPN changes.
 * Hovering springs it open into a panel of tabs (see `tabs` in the config).
 * On Hyprland it hides while a window is fullscreen on its monitor.
 * Everything here is driven by Config (~/.config/notchy/config.json, or the Settings tab).
 */
Scope {
    id: scope

    // screenName: the monitor that should react. On Hyprland it is asked of hyprctl, because
    // Hyprland.focusedMonitor can go stale; elsewhere it is empty and the first notch reacts.
    signal openRequested(string tab, string screenName)
    signal toggleRequested(string screenName)
    // Ctrl+V anywhere; only the island under the pointer acts on it.
    signal pasteRequested()

    readonly property var opts: Config.options
    readonly property bool onHyprland: (Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") ?? "").length > 0
    // The monitors that get a notch: `position.screens`, or all of them.
    readonly property var islandScreens: {
        const list = opts.position.screens;
        const all = Quickshell.screens;
        if (!list || list.length === 0) return all;
        const picked = all.filter(screen => list.includes(screen.name));
        return picked.length > 0 ? picked : all; // a typo must not hide the notch everywhere
    }
    readonly property string firstScreenName: islandScreens[0]?.name ?? ""

    readonly property var tabList: Tabs.shown
    readonly property var tabIds: Tabs.shownIds
    // A file finished downloading into ~/Downloads (path without file://).
    signal downloadFinished(string path)

    // One watcher for every screen. Browsers write to name.part / name.crdownload and
    // rename it when done; plain writes finish with "changes done". A finished file
    // whose partial twin was seen recently is reported by the rename instead.
    Process {
        id: downloadWatch
        readonly property string dir: FileUtils.trimFileProtocol(Paths.downloads)
        readonly property var partial: /\.(part|crdownload|download|tmp|partial)$/i
        property var recentPartials: ({})
        property var reported: ({})
        running: scope.opts.activities.downloads
        // Line-buffered: into a pipe gio holds its output back until ~4 KB pile up,
        // so events arrived late or not at all.
        command: ["stdbuf", "-oL", "gio", "monitor", "-d", dir]
        stdout: SplitParser {
            onRead: line => downloadWatch.handle(line)
        }
        function handle(line) {
            const renamed = line.match(/^.*?: (.+): renamed to (.+)$/);
            if (renamed) {
                if (partial.test(renamed[1])) IslandProgress.remove("dl:" + renamed[1]);
                if (partial.test(renamed[1]) && !partial.test(renamed[2])) report(renamed[2]);
                return;
            }
            const done = line.match(/^.*?: (.+): (created|changes done)$/);
            if (!done) return;
            const path = done[1];
            const name = path.split("/").pop();
            if (name.startsWith(".")) return;
            if (partial.test(path)) {
                const next = Object.assign({}, recentPartials);
                next[path.replace(partial, "")] = Date.now();
                recentPartials = next;
                // A download in progress: show it live, with its size so far.
                if (IslandProgress.indexOf("dl:" + path) < 0)
                    IslandProgress.begin("dl:" + path, name.replace(partial, ""), "download");
                return;
            }
            // Wait a moment: a browser may create the empty final name before its .part.
            if (done[2] === "changes done") {
                pending = pending.concat([{ path: path, at: Date.now() }]);
                settle.restart();
            }
        }
        property var pending: []
        function flushPending() {
            const now = Date.now();
            for (const p of pending) {
                const partialAt = recentPartials[p.path] ?? 0;
                if (now - partialAt > 600000) report(p.path);
            }
            pending = [];
        }
        function report(path) {
            if (path.startsWith(dir + "/.") || Date.now() - (reported[path] ?? 0) < 5000) return;
            const next = Object.assign({}, reported);
            next[path] = Date.now();
            reported = next;
            scope.downloadFinished(path);
        }
        // gio exits if the folder is missing or moved; try again later.
        onExited: if (scope.opts.activities.downloads) restartWatch.start()
    }
    Timer { id: restartWatch; interval: 30000; onTriggered: downloadWatch.running = scope.opts.activities.downloads }
    Timer { id: settle; interval: 1500; onTriggered: downloadWatch.flushPending() }

    function formatBytes(bytes: real): string {
        if (bytes >= 1073741824) return `${(bytes / 1073741824).toFixed(1)} GB`;
        if (bytes >= 1048576) return `${(bytes / 1048576).toFixed(1)} MB`;
        return `${Math.max(1, Math.round(bytes / 1024))} KB`;
    }
    function formatDuration(seconds: int): string {
        const s = Math.max(0, seconds);
        const h = Math.floor(s / 3600);
        const m = Math.floor((s % 3600) / 60);
        const ss = String(s % 60).padStart(2, "0");
        return h > 0 ? `${h}:${String(m).padStart(2, "0")}:${ss}` : `${m}:${ss}`;
    }

    // Size so far of each download in progress. A partial file that disappears
    // (cancelled, or finished under a name gio didn't report) drops its job.
    Process {
        id: downloadSizes
        stdout: StdioCollector {
            onStreamFinished: {
                for (const line of text.split("\n")) {
                    const tab = line.indexOf("\t");
                    if (tab < 0) continue;
                    const size = line.slice(0, tab);
                    const id = "dl:" + line.slice(tab + 1);
                    if (size === "-") IslandProgress.remove(id);
                    else IslandProgress.update(id, -1, scope.formatBytes(parseInt(size) || 0));
                }
            }
        }
    }
    Timer {
        interval: 2000
        repeat: true
        running: IslandProgress.jobs.some(j => j.kind === "download")
        onTriggered: {
            if (downloadSizes.running) return;
            const paths = IslandProgress.jobs.filter(j => j.kind === "download").map(j => j.id.slice(3));
            downloadSizes.command = ["sh", "-c",
                "for f; do s=$(stat -c %s -- \"$f\" 2>/dev/null) || s=-; printf '%s\\t%s\\n' \"$s\" \"$f\"; done",
                "sh"].concat(paths);
            downloadSizes.running = true;
        }
    }

    // Monitors whose visible workspace has a real fullscreen window (maximised doesn't count).
    // Hyprland only: asked of hyprctl on Hyprland events, as Quickshell's own monitor state can go stale.
    property var fullscreenScreens: ({})
    Process {
        id: fullscreenProc
        command: ["sh", "-c", "hyprctl -j monitors; echo '@@'; hyprctl -j clients"]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.split("@@");
                if (parts.length < 2) return;
                try {
                    const monitors = JSON.parse(parts[0]);
                    const clients = JSON.parse(parts[1]);
                    const map = {};
                    for (const m of monitors) {
                        const shown = [m.activeWorkspace?.id, m.specialWorkspace?.id].filter(id => id !== undefined && id !== 0);
                        map[m.name] = clients.some(c => shown.includes(c.workspace?.id) && ((c.fullscreen ?? 0) & 2) !== 0);
                    }
                    scope.fullscreenScreens = map;
                } catch (e) {}
            }
        }
    }
    Timer {
        id: fullscreenCheck
        interval: 120
        running: scope.onHyprland // once at start
        onTriggered: {
            if (!scope.onHyprland) return;
            if (fullscreenProc.running) restart();
            else fullscreenProc.running = true;
        }
    }
    // Hyprland's event socket, read by a tiny helper (Quickshell's Hyprland.rawEvent does not
    // deliver these events on every Hyprland build). It prints only the events that can change
    // what is fullscreen.
    Process {
        id: hyprEvents
        running: scope.onHyprland && scope.opts.behavior.hideInFullscreen
        command: ["python3", "-u", "-c", [
            "import os, socket, sys",
            "watched = {'fullscreen', 'workspace', 'workspacev2', 'focusedmon', 'focusedmonv2', 'openwindow',",
            "           'closewindow', 'movewindow', 'movewindowv2', 'activespecial', 'activespecialv2'}",
            "s = socket.socket(socket.AF_UNIX)",
            "s.connect(f\"{os.environ['XDG_RUNTIME_DIR']}/hypr/{os.environ['HYPRLAND_INSTANCE_SIGNATURE']}/.socket2.sock\")",
            "for line in s.makefile('r', errors='replace'):",
            "    if line.split('>>', 1)[0] in watched: print(line, end='', flush=True)"
        ].join("\n")]
        stdout: SplitParser {
            onRead: _ => fullscreenCheck.restart()
        }
        // Hyprland restarted or the helper died: try again shortly.
        onExited: if (scope.onHyprland) hyprEventsRetry.start()
    }
    Timer { id: hyprEventsRetry; interval: 3000; onTriggered: hyprEvents.running = true }

    // ─────────── Next calendar event (countdown pill) ───────────
    // Loading here also makes the Calendar tab able to save events and send reminders.
    Component.onCompleted: IslandCalendar.load()
    property real nowMs: Date.now()
    // The next event starting within 30 minutes, or that started under 5 minutes ago.
    property var upcomingEvent: null
    function refreshUpcoming(): void {
        nowMs = Date.now();
        const ev = (IslandCalendar.events ?? []).find(e => e.start - nowMs <= 30 * 60000 && nowMs - e.start < 5 * 60000);
        upcomingEvent = ev ? { title: ev.title, start: ev.start } : null;
    }
    Timer { interval: 15000; repeat: true; running: true; triggeredOnStart: true; onTriggered: scope.refreshUpcoming() }
    Connections {
        target: IslandCalendar
        function onEventsChanged() { scope.refreshUpcoming(); }
    }

    // ─────────── Lyrics in the closed pill ───────────
    // Sends the playing track's title, artist, album and length to lrclib.net (as the Music tab does).
    readonly property bool lyricsInPill: opts.media.lyricsInPill && opts.activities.media
    Binding {
        target: Lyrics
        property: "pillWanted"
        value: scope.lyricsInPill && (MprisController.activePlayer?.trackTitle ?? "").length > 0
    }
    Timer {
        interval: 500
        repeat: true
        running: Lyrics.pillWanted && Lyrics.status === "ready" && (MprisController.activePlayer?.isPlaying ?? false)
        onTriggered: {
            const p = MprisController.activePlayer;
            if (!p) return;
            p.positionChanged();
            Lyrics.updatePosition(p.position);
        }
    }

    // ─────────── Wi-Fi and VPN changes ───────────
    // nmcli monitor (NetworkManager) wakes us; the active connections are then compared with
    // the last look. Devices in `network.ignoreInterfaces` (e.g. an always-on mesh) never count.
    signal networkEvent(string icon, string text, bool good)
    property var netState: null
    Process {
        id: netMonitor
        running: scope.opts.activities.network
        command: ["stdbuf", "-oL", "nmcli", "monitor"]
        stdout: SplitParser { onRead: _ => netCheck.restart() }
        onExited: if (scope.opts.activities.network) netMonitorRetry.start()
    }
    Timer { id: netMonitorRetry; interval: 15000; onTriggered: netMonitor.running = scope.opts.activities.network }
    Timer {
        id: netCheck
        interval: 1500
        running: scope.opts.activities.network // first look at start, without a flash
        onTriggered: {
            if (netQuery.running) restart();
            else netQuery.running = true;
        }
    }
    Process {
        id: netQuery
        command: ["nmcli", "-t", "-f", "NAME,TYPE,DEVICE", "connection", "show", "--active"]
        stdout: StdioCollector { onStreamFinished: scope.applyNetwork(text) }
    }
    function ignoredDevice(device: string): bool {
        return (opts.network.ignoreInterfaces ?? []).some(prefix => prefix.length > 0 && device.startsWith(prefix));
    }
    function applyNetwork(text: string): void {
        let wifi = "";
        let ethernet = "";
        const vpns = [];
        for (const line of text.split("\n")) {
            if (line.length === 0) continue;
            // TYPE and DEVICE never contain ':'; a NAME may (escaped as \:).
            const parts = line.split(":");
            const device = parts.pop();
            const type = parts.pop();
            const name = parts.join(":").replace(/\\/g, "");
            if (scope.ignoredDevice(device)) continue;
            if (type === "802-11-wireless") { if (!wifi) wifi = name; }
            else if (type === "802-3-ethernet") { if (!ethernet) ethernet = name; }
            else if (["vpn", "wireguard", "tun"].includes(type)) vpns.push(name);
        }
        const prev = netState;
        netState = { wifi: wifi, ethernet: ethernet, vpns: vpns };
        if (!prev) return;
        if (wifi !== prev.wifi) {
            if (wifi.length > 0) networkEvent("wifi", `Connected to ${wifi}`, true);
            else if (ethernet.length === 0) networkEvent("wifi_off", "Wi-Fi disconnected", false);
        }
        if (ethernet.length > 0 && prev.ethernet.length === 0) networkEvent("lan", "Ethernet connected", true);
        // VPN last, so a VPN dropping is what stays on screen.
        for (const v of vpns) if (!prev.vpns.includes(v)) networkEvent("vpn_lock", `VPN on · ${v}`, true);
        for (const v of prev.vpns) if (!vpns.includes(v)) networkEvent("vpn_key_off", `VPN off · ${v}`, false);
    }

    property string _pendingTab: ""
    property bool _pendingToggle: false

    function request(tab: string, toggle: bool): void {
        _pendingTab = tab;
        _pendingToggle = toggle;
        if (onHyprland) focusedMonitorProc.running = true;
        else deliver("");
    }
    function deliver(name: string): void {
        if (_pendingToggle) toggleRequested(name);
        else openRequested(_pendingTab, name);
    }

    Process {
        id: focusedMonitorProc
        command: ["hyprctl", "-j", "monitors"]
        stdout: StdioCollector {
            onStreamFinished: {
                let name = Hyprland.focusedMonitor?.name ?? "";
                try {
                    const focused = JSON.parse(text).find(m => m.focused);
                    if (focused) name = focused.name;
                } catch (e) {}
                scope.deliver(name);
            }
        }
    }

    Variants {
        model: scope.islandScreens

        LazyLoader {
            id: loader
            required property ShellScreen modelData
            active: Config.ready

            component: PanelWindow {
                id: win
                screen: loader.modelData
                color: "transparent"
                exclusionMode: ExclusionMode.Ignore
                exclusiveZone: 0
                // Own namespace, so compositor rules (blur, animations) can target it: "notchy".
                WlrLayershell.namespace: "notchy"
                WlrLayershell.layer: WlrLayer.Overlay
                // Never grab the keyboard: it is taken only when you click a text field,
                // so opening the island can't steal typing meant for another window.
                // OnDemand only takes the keyboard when the panel is clicked, so this never steals
                // typing; it lets Ctrl+Tab and Esc work on every tab once you've clicked in.
                WlrLayershell.keyboardFocus: island.expanded || notifCard.replying
                    ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
                // Only as big as the island can get (anchored top; centred by the compositor unless
                // `position.anchor` pins it to a side). A full-width transparent surface would be
                // redrawn and composited every frame.
                readonly property string side: scope.opts.position.anchor
                anchors.top: true
                anchors.left: side === "left"
                anchors.right: side === "right"
                implicitWidth: Math.min(screen?.width ?? 1920, 1320)
                implicitHeight: Math.min(screen?.height ?? 1080, IslandStyle.topGap + 520)

                mask: Region {
                    // Hidden for a fullscreen window: let every click through.
                    item: island.hiddenForFullscreen ? null : hitArea
                    // The tab strip is invisible while closed but still has geometry; counting it
                    // then made the empty space under the pill open the island.
                    Region { item: island.expanded && scope.tabList.length > 1 ? tabStrip : null }
                }

                FocusScope {
                    id: island
                    anchors.fill: parent
                    focus: true

                    readonly property string screenName: win.screen?.name ?? ""
                    readonly property bool onFocusedMonitor: Hyprland.focusedMonitor?.name === screenName
                    property bool expanded: false
                    property string currentTab: scope.tabIds[0] ?? "nook"
                    // A tab removed in the config while it was open: fall back to the first one.
                    Connections {
                        target: scope
                        function onTabIdsChanged() {
                            if (!scope.tabIds.includes(island.currentTab)) island.currentTab = scope.tabIds[0];
                        }
                    }

                    // Out of the way of games and fullscreen video; critical notifications still show.
                    readonly property bool hiddenForFullscreen: scope.opts.behavior.hideInFullscreen
                        && (scope.fullscreenScreens[screenName] ?? false)
                        && !(flashKind === "notification" && (transientData.critical ?? false))
                        && flashKind !== "battery"
                    onHiddenForFullscreenChanged: if (hiddenForFullscreen) close()
                    opacity: hiddenForFullscreen ? 0 : 1
                    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    transform: Translate {
                        y: island.hiddenForFullscreen ? -18 : 0
                        Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                    }

                    // On the root so buttons (which take hover themselves) don't hide it.
                    // The window's input mask limits it to the notch body and the tab strip.
                    HoverHandler { id: islandHover }

                    readonly property bool wantsKeyboard: currentTab === "notes"
                        || (currentTab === "calendar" && calendarPage.editing)
                        || currentTab === "settings"
                    readonly property bool hovered: islandHover.hovered
                    readonly property bool pinned: dropArea.containsDrag
                        || (currentTab === "calendar" && calendarPage.holdOpen)
                        || (currentTab === "settings" && settingsPage.holdOpen)
                        || (currentTab === "notes" && notesPage.holdOpen)

                    readonly property var player: MprisController.activePlayer
                    readonly property bool hasMedia: scope.opts.activities.media && !!player && (player.trackTitle ?? "").length > 0
                    // Synced lyrics are available: the media pill widens to show the current line.
                    readonly property bool lyricsOn: hasMedia && scope.lyricsInPill && Lyrics.status === "ready"
                    readonly property string lyricLine: lyricsOn && Lyrics.currentIndex >= 0
                        ? (Lyrics.lines[Lyrics.currentIndex]?.text ?? "") : ""
                    // Ongoing activities, most important first. The first one owns the notch;
                    // the second rides along in the side bubble.
                    readonly property list<string> ongoing: {
                        const list = [];
                        const a = scope.opts.activities;
                        if (a.recording && ScreenRecord.recording) list.push("recording");
                        if (a.calendar && scope.upcomingEvent) list.push("event");
                        if (IslandProgress.jobs.some(j => j.kind === "download" ? a.downloads : a.jobs)) list.push("progress");
                        if (TimerService.pomodoroRunning) list.push("timer");
                        if (hasMedia) list.push("media");
                        return list;
                    }
                    // A transient event (volume, brightness, charger, Bluetooth, download)
                    // takes over for a moment, then hands the notch back.
                    property string flashKind: ""
                    property var transientData: ({})
                    readonly property string activity: flashKind.length > 0 ? flashKind
                        : ongoing.length > 0 ? ongoing[0] : "idle"
                    readonly property string bubbleActivity: flashKind.length > 0
                        ? (ongoing.length > 0 ? ongoing[0] : "")
                        : (ongoing.length > 1 ? ongoing[1] : "")

                    // The notification being shown; kept while the card fades out.
                    property var lastNotif: null
                    function flash(kind, data, ms) {
                        // Don't pull a notification away from under the pointer or a half-typed reply.
                        // A battery warning always gets through; a new notification waits for a reply in progress.
                        const busyCard = flashKind === "notification" && (hovered || notifCard.replying);
                        if (busyCard && kind !== "notification" && kind !== "battery") return;
                        if (kind === "notification" && flashKind === "notification" && notifCard.replying) return;
                        if (kind === "notification") lastNotif = data.notif;
                        transientData = data ?? {};
                        flashKind = kind;
                        transientTimer.interval = ms ?? 1600;
                        transientTimer.restart();
                    }
                    Timer { id: transientTimer; onTriggered: island.flashKind = "" }
                    readonly property string timerText: {
                        const s = Math.max(0, TimerService.pomodoroSecondsLeft);
                        return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`;
                    }

                    readonly property real padX: 22
                    readonly property real padTop: 14
                    readonly property real padBottom: 18
                    readonly property real ear: 0

                    readonly property real collapsedWidth: ({
                        idle: IslandStyle.idleWidth, media: lyricsOn ? 400 : 262, timer: 262,
                        volume: 318, brightness: 318, charging: 300, bluetooth: 320, download: 340,
                        recording: 262, progress: 320, progressDone: 320, shared: 320, notification: 420,
                        event: 320, battery: 300, network: 330
                    })[activity] ?? 262
                    readonly property Item currentPage: ({
                        nook: nookPage, music: musicPage, calendar: calendarPage,
                        tray: trayPage, notes: notesPage,
                        mirror: mirrorPage, settings: settingsPage
                    })[currentTab] ?? nookPage
                    readonly property real expandedWidth: Math.min(win.width - 24, currentPage.implicitWidth + 2 * (padX + ear))
                    readonly property real expandedHeight: currentPage.implicitHeight + padTop + padBottom

                    function open(tab) {
                        if (tab && scope.tabIds.includes(tab)) currentTab = tab;
                        closeTimer.stop();
                        expanded = true;
                    }
                    // From a shortcut or IPC: open, and close again on its own if the pointer
                    // never comes over and nothing is typed. Typing needs a click in the text field.
                    function openFromShortcut(tab) {
                        open(tab);
                        if (!hovered) idleCloseTimer.restart();
                    }
                    function close() {
                        openTimer.stop();
                        expanded = false;
                    }

                    onHoveredChanged: {
                        // A notification card grows in place instead of opening the panel, and
                        // waits while the pointer is on it.
                        if (activity === "notification" && !expanded) {
                            if (hovered) transientTimer.stop();
                            else if (!notifCard.replying) {
                                transientTimer.interval = 2500;
                                transientTimer.restart();
                            }
                            return;
                        }
                        // While recording, a click on the pill stops it, so hovering doesn't open
                        // the panel. Scroll down on the notch or use the shortcut to open it.
                        if (activity === "recording" && !expanded) return;
                        if (hovered) {
                            closeTimer.stop();
                            if (!expanded && scope.opts.behavior.openOnHover) openTimer.restart();
                        } else {
                            openTimer.stop();
                            if (expanded && !pinned) closeTimer.restart();
                        }
                    }
                    // When a pin drops (typing finished, a drag ended), leave time to read before closing.
                    onPinnedChanged: if (!pinned && !hovered && expanded) idleCloseTimer.restart()
                    onExpandedChanged: {
                        if (expanded && wantsKeyboard) currentPage.forceActiveFocus();
                        if (!expanded) idleCloseTimer.stop();
                    }
                    // Keep keyboard focus on the island when moving to a tab without text fields,
                    // so it isn't left on a hidden page.
                    onCurrentTabChanged: if (expanded) { if (wantsKeyboard) currentPage.forceActiveFocus(); else island.forceActiveFocus(); }

                    Keys.onEscapePressed: close()
                    // Ctrl+Tab / Ctrl+Shift+Tab (or Ctrl+PgDn / PgUp) step through the tabs.
                    function stepTab(delta: int): void {
                        const ids = scope.tabIds;
                        const i = Math.max(0, ids.indexOf(currentTab));
                        currentTab = ids[(i + delta + ids.length) % ids.length];
                    }
                    Keys.onPressed: event => {
                        if (!expanded || !(event.modifiers & Qt.ControlModifier)) return;
                        if (event.key === Qt.Key_Tab || event.key === Qt.Key_PageDown) { stepTab(1); event.accepted = true; }
                        else if (event.key === Qt.Key_Backtab || event.key === Qt.Key_PageUp) { stepTab(-1); event.accepted = true; }
                    }

                    Timer { id: openTimer; interval: Math.max(0, scope.opts.behavior.hoverOpenDelay); onTriggered: island.expanded = true }
                    Timer { id: closeTimer; interval: Math.max(0, scope.opts.behavior.closeDelay); onTriggered: if (!island.hovered && !island.pinned) island.expanded = false }
                    Timer {
                        id: idleCloseTimer
                        interval: 8000
                        onTriggered: {
                            if (island.hovered) return;
                            if (island.pinned) restart();
                            else island.expanded = false;
                        }
                    }

                    // A shortcut names a monitor; with no name (not Hyprland, or it has no notch) the first notch answers.
                    function isTarget(name: string): bool {
                        if (name === screenName) return true;
                        const known = scope.islandScreens.some(s => s.name === name);
                        return !known && screenName === scope.firstScreenName;
                    }
                    Connections {
                        target: scope
                        function onOpenRequested(tab, screenName) {
                            if (island.isTarget(screenName)) island.openFromShortcut(tab);
                        }
                        function onToggleRequested(screenName) {
                            if (!island.isTarget(screenName)) return;
                            if (island.expanded) island.close(); else island.openFromShortcut("");
                        }
                        function onPasteRequested() {
                            if (!island.hovered || clipToTray.running) return;
                            clipToTray.running = true;
                        }
                    }

                    // Ctrl+V with the pointer on the island: park the clipboard item in the Files Tray.
                    Process {
                        id: clipToTray
                        property list<string> found: []
                        command: [`${Paths.scriptPath}/clip-to-tray.sh`]
                        onStarted: found = []
                        stdout: SplitParser {
                            onRead: line => clipToTray.found.push(line.trim())
                        }
                        onExited: {
                            if (found.length === 0) return;
                            FileShelf.addPaths(found);
                            island.open("tray");
                        }
                    }

                    // ─────────────── Live activity sources ───────────────
                    // Volume and brightness can stand in for your system's on-screen display.
                    // Ignore the burst of change signals while services start up.
                    property bool sourcesArmed: false
                    Timer { running: true; interval: 2500; onTriggered: island.sourcesArmed = true }

                    Connections {
                        target: Audio.sink?.audio ?? null
                        function onVolumeChanged() { island.flashVolume(); }
                        function onMutedChanged() { island.flashVolume(); }
                    }
                    function flashVolume() {
                        if (!sourcesArmed || !Audio.ready || !scope.opts.activities.volume) return;
                        flash("volume", {}, 1500);
                    }
                    Connections {
                        target: Brightness
                        function onBrightnessChanged() {
                            if (island.sourcesArmed && scope.opts.activities.brightness) island.flash("brightness", {}, 1500);
                        }
                    }
                    Connections {
                        target: Battery
                        function onIsChargingChanged() {
                            if (island.sourcesArmed && scope.opts.activities.charging && Battery.available && Battery.isCharging)
                                island.flash("charging", {}, 3200);
                        }
                    }
                    property list<string> knownBluetooth: []
                    readonly property list<var> connectedBluetooth: BluetoothStatus.connectedDevices
                    onConnectedBluetoothChanged: {
                        const now = connectedBluetooth.map(d => d.address);
                        const fresh = connectedBluetooth.find(d => !knownBluetooth.includes(d.address));
                        knownBluetooth = now;
                        if (fresh && sourcesArmed && scope.opts.activities.bluetooth) flash("bluetooth", { device: fresh }, 3600);
                    }
                    Connections {
                        target: scope
                        function onDownloadFinished(path) {
                            if (scope.opts.activities.downloads) island.flash("download", { path: path }, 5000);
                        }
                    }
                    // Notifications (only with `notifications.enabled`: Notchy is then the notification daemon).
                    Connections {
                        target: Notifications
                        function onNotify(notif) {
                            if (!notif.popup) return; // do not disturb
                            const critical = notif.urgency === NotificationUrgency.Critical.toString();
                            const fullscreen = scope.fullscreenScreens[island.screenName] ?? false;
                            if (fullscreen && !critical && !scope.opts.notifications.showOverFullscreen) return;
                            const ms = Math.max(1500, scope.opts.notifications.timeout);
                            island.flash("notification", { notif: notif, critical: critical }, critical ? Math.max(ms, 12000) : ms);
                        }
                        function onDiscard(id) {
                            if (island.flashKind === "notification" && island.lastNotif?.notificationId === id)
                                island.flashKind = "";
                        }
                    }
                    onActivityChanged: if (activity !== "notification") notifCard.reset()
                    Connections {
                        target: ScreenRecord
                        function onFinished(path) {
                            if (path.length > 0 && scope.opts.activities.recording) island.flash("download", { path: path, icon: "videocam" }, 6000);
                        }
                    }
                    Connections {
                        target: IslandProgress
                        function onDone(label, ok, seconds) {
                            if (scope.opts.activities.jobs) island.flash("progressDone", { label: label, ok: ok, seconds: seconds }, ok ? 4000 : 7000);
                        }
                    }
                    Connections {
                        target: Battery
                        function onIsLowAndNotChargingChanged() {
                            if (scope.opts.activities.battery && Battery.available && Battery.isLowAndNotCharging && !Battery.isCriticalAndNotCharging)
                                island.flash("battery", { critical: false }, 8000);
                        }
                        function onIsCriticalAndNotChargingChanged() {
                            if (scope.opts.activities.battery && Battery.available && Battery.isCriticalAndNotCharging)
                                island.flash("battery", { critical: true }, 10000);
                        }
                    }
                    Connections {
                        target: scope
                        function onNetworkEvent(icon, text, good) {
                            if (scope.opts.activities.network) island.flash("network", { icon: icon, text: text, good: good }, good ? 3000 : 5000);
                        }
                    }
                    Connections {
                        target: PhoneShare
                        function onResult(ok, message) { island.flash("shared", { ok: ok, message: message }, ok ? 3500 : 5000); }
                    }

                    // ───────────────────────── Body ─────────────────────────
                    Item {
                        id: hitArea
                        // Only the part on screen (a tucked notch is mostly above the edge),
                        // and never thinner than 8 px so the sliver stays easy to hover.
                        x: body.x
                        y: Math.max(0, body.y)
                        width: body.width
                        height: Math.max(8, body.y + body.height - y)

                        // Drag the closed notch: sideways to move it (it snaps to the left,
                        // centre or right third of the screen), up to tuck it away, down to
                        // bring it back. The choice is saved to the config.
                        DragHandler {
                            id: dragger
                            target: null
                            enabled: !island.expanded && scope.opts.behavior.gestures
                            dragThreshold: 10
                            onActiveTranslationChanged: {
                                if (!active) return;
                                const t = activeTranslation;
                                const horizontal = Math.abs(t.x) > Math.abs(t.y);
                                const w = body.width;
                                const base = island.bodyX(w);
                                // Keep the pill inside its window while it follows the pointer.
                                island.dragX = horizontal ? Math.max(-base, Math.min(win.width - w - base, t.x)) : 0;
                                island.dragY = horizontal ? 0 : Math.max(-40, Math.min(40, t.y));
                            }
                            onActiveChanged: if (!active) island.finishDrag()
                        }

                        // Hover is tracked once, on the island root (see islandHover).

                        TapHandler {
                            enabled: !island.expanded
                            onTapped: {
                                if (island.activity === "recording") {
                                    ScreenRecord.stop();
                                    return;
                                }
                                // The card handles its own clicks.
                                if (island.activity === "notification") return;
                                // A finished download (or recording) goes straight into the Tray.
                                if (island.activity === "download" && island.transientData.path) {
                                    FileShelf.addPaths([island.transientData.path]);
                                    island.flashKind = "";
                                    island.open("tray");
                                    return;
                                }
                                island.open(island.activity === "media" ? "music" : "");
                            }
                        }

                        // Gestures: swipe down (or scroll down) on the notch to open it, up to
                        // close it; swipe sideways on the closed notch to change track.
                        WheelHandler {
                            id: swipe
                            property real accX: 0
                            property real accY: 0
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            enabled: scope.opts.behavior.gestures
                            onWheel: event => {
                                const dx = event.pixelDelta.x !== 0 ? event.pixelDelta.x : event.angleDelta.x / 4;
                                const dy = event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.angleDelta.y / 4;
                                accX += dx;
                                accY += dy;
                                swipeReset.restart();
                                if (!island.expanded && Math.abs(accX) > 60 && Math.abs(accX) > Math.abs(accY)) {
                                    if (island.player) {
                                        if (accX < 0) island.player.next(); else island.player.previous();
                                    }
                                    accX = 0; accY = 0;
                                } else if (accY < -30 && !island.expanded) {
                                    island.open("");
                                    accX = 0; accY = 0;
                                } else if (accY > 60 && !island.expanded && island.activity === "notification") {
                                    // Flick a notification away (it stays in the history).
                                    island.flashKind = "";
                                    accX = 0; accY = 0;
                                } else if (accY > 60 && island.expanded && island.currentPage === nookPage) {
                                    island.close();
                                    accX = 0; accY = 0;
                                }
                            }
                        }
                        Timer { id: swipeReset; interval: 260; onTriggered: { swipe.accX = 0; swipe.accY = 0; } }

                        DropArea {
                            id: dropArea
                            anchors.fill: parent
                            keys: ["text/uri-list"]
                            onEntered: island.open("tray")
                            onDropped: drop => {
                                if (drop.hasUrls) {
                                    // Dropped on the Tray's phone zone: send it to the phone instead.
                                    const x = dropArea.mapToItem(trayPage, drop.x, drop.y).x;
                                    const toPhone = island.expanded && island.currentTab === "tray" && trayPage.inPhoneZone(x);
                                    // Still sending the last drop: keep these in the Tray rather than lose them.
                                    if (!toPhone || !PhoneShare.send(drop.urls))
                                        FileShelf.add(drop.urls);
                                }
                                drop.acceptProposedAction();
                            }
                        }
                    }

                    // ─────────────── Drag to move, drag up to tuck ───────────────
                    property real dragX: 0
                    property real dragY: 0
                    // Tucked away, unless something needs showing (a pop-up, the pointer, the open panel).
                    readonly property bool tucked: scope.opts.position.tucked ?? false
                    readonly property bool tuckedNow: tucked && !expanded && !hovered && flashKind.length === 0 && !dragger.active
                    // Where a drop would snap: the third of the screen under the pill's centre.
                    readonly property string dragTarget: {
                        const sw = win.screen?.width ?? win.width;
                        const cx = windowScreenX + body.x + body.width / 2;
                        return cx < sw / 3 ? "left" : cx > 2 * sw / 3 ? "right" : "center";
                    }
                    readonly property bool draggingSideways: dragger.active && Math.abs(dragX) > 0
                    function finishDrag() {
                        const dx = dragX;
                        const dy = dragY;
                        const target = dragTarget;
                        dragX = 0;
                        dragY = 0;
                        if (dy <= -24) scope.opts.position.tucked = true;
                        else if (dy >= 24) scope.opts.position.tucked = false;
                        else if (Math.abs(dx) > 24 && target !== scope.opts.position.anchor) {
                            scope.opts.position.anchor = target;
                            landPop.restart();
                        }
                    }
                    // A small bounce where the notch lands after a move.
                    SequentialAnimation {
                        id: landPop
                        NumberAnimation { target: body; property: "scale"; to: 0.92; duration: 70 }
                        NumberAnimation { target: body; property: "scale"; to: 1; duration: IslandStyle.popDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: IslandStyle.pop }
                    }

                    // Where this window sits on the screen.
                    readonly property real windowScreenX: win.side === "left" ? 0
                        : win.side === "right" ? (win.screen?.width ?? win.width) - win.width
                        : Math.round(((win.screen?.width ?? win.width) - win.width) / 2)
                    // Where the pill sits in the window: centred, or `position.marginX` from a side
                    // (leaving room for the privacy capsule on the left and the bubble on the right).
                    function bodyX(w: real): real {
                        const m = Math.max(0, scope.opts.position.marginX);
                        if (win.side === "left") return Math.round(m + privacyPill.extent);
                        if (win.side === "right") return Math.round(width - w - m - bubble.extent);
                        return Math.round((width - w) / 2);
                    }

                    // Wallpaper glow behind the glass, under the body's black-to-clear gradient.
                    GlassBackdrop {
                        x: body.x
                        y: body.y
                        width: body.width
                        height: body.height
                        radius: body.radius
                        screenX: island.windowScreenX + body.x
                        screenY: body.y
                        screenWidth: win.screen?.width ?? 1920
                        screenHeight: win.screen?.height ?? 1080
                        opacity: body.glass
                        visible: opacity > 0
                    }

                    // Floating pill, detached from the screen edge and from the bar pills.
                    Rectangle {
                        id: body
                        readonly property real e: 0 // no notch ears in the floating style
                        readonly property real r: radius
                        // 0 = closed black pill, 1 = open Liquid Glass. Follows the spring, so the
                        // wallpaper starts glowing through as the panel grows.
                        property real glass: island.expanded && IslandStyle.glass ? IslandStyle.glassStrength : 0
                        Behavior on glass {
                            NumberAnimation {
                                duration: island.expanded ? 420 : 160
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: IslandStyle.fade
                            }
                        }
                        // The band under the camera stays black, like the menu bar behind it.
                        readonly property real band: Math.min(0.4, 46 / Math.max(1, height))
                        x: island.bodyX(width) + island.dragX
                        // Tucked: slid up behind the screen edge so only a sliver shows.
                        y: IslandStyle.topGap + island.dragY - (island.tuckedNow ? height - 6 - IslandStyle.topGap : 0)
                        Behavior on y {
                            enabled: !dragger.active
                            NumberAnimation { duration: 360; easing.type: Easing.BezierSpline; easing.bezierCurve: island.tuckedNow ? IslandStyle.settleClose : IslandStyle.pop }
                        }
                        readonly property bool card: !island.expanded && island.activity === "notification"
                        width: island.expanded ? island.expandedWidth : island.tuckedNow ? 84 : island.collapsedWidth
                        height: island.expanded ? island.expandedHeight
                            : card ? Math.max(IslandStyle.pillHeight, notifCard.implicitHeight) : IslandStyle.pillHeight
                        radius: island.expanded ? IslandStyle.expandedRadius
                            : card ? 18 : IslandStyle.collapsedRadius
                        antialiasing: true
                        gradient: Gradient {
                            GradientStop { position: 0; color: IslandStyle.base }
                            GradientStop { position: body.band; color: IslandStyle.base }
                            GradientStop {
                                position: body.band + (1 - body.band) * 0.45
                                color: Qt.rgba(IslandStyle.base.r, IslandStyle.base.g, IslandStyle.base.b, 1 - (1 - IslandStyle.glassMidAlpha) * body.glass)
                            }
                            GradientStop { position: 1; color: Qt.rgba(IslandStyle.base.r, IslandStyle.base.g, IslandStyle.base.b, 1 - (1 - IslandStyle.glassBottomAlpha) * body.glass) }
                        }

                        // Glass rim and a faint sheen along the lower edge, where light catches it.
                        Rectangle {
                            anchors.fill: parent
                            radius: parent.radius
                            color: "transparent"
                            border.width: 1
                            border.color: IslandStyle.glassRim
                            opacity: body.glass
                            visible: opacity > 0
                            antialiasing: true
                        }
                        Rectangle {
                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 1 }
                            height: parent.height * 0.35
                            radius: Math.max(0, parent.radius - 1)
                            opacity: body.glass
                            visible: opacity > 0
                            gradient: Gradient {
                                GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0) }
                                GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 0.045) }
                            }
                        }

                        Behavior on width { animation: morph.createObject(this) }
                        Behavior on height { animation: morph.createObject(this) }
                        Behavior on radius { animation: morph.createObject(this) }

                        Component {
                            id: morph
                            NumberAnimation {
                                duration: island.expanded ? IslandStyle.springOpenDuration : IslandStyle.settleCloseDuration
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: island.expanded ? IslandStyle.springOpen : IslandStyle.settleClose
                            }
                        }
                    }

                    // Soft drop shadow under the open panel
                    RectangularShadow {
                        anchors.fill: body
                        anchors.leftMargin: body.e + 6
                        anchors.rightMargin: body.e + 6
                        anchors.topMargin: 20
                        z: -1
                        radius: body.r
                        blur: 28
                        offset: Qt.vector2d(0, 8)
                        // Under the 0.3 ignore_alpha, so Hyprland doesn't blur a halo around the glass.
                        color: Qt.rgba(0, 0, 0, 0.26)
                        opacity: island.expanded ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: IslandStyle.fadeDuration } }
                    }

                    // ─────────────── Collapsed: live activity ───────────────
                    // `shown` trails `activity`: the old content leaves (no bounce), then the new one
                    // pops in with a light bounce while the pill springs to its new width.
                    Item {
                        id: liveActivity
                        property string shown: island.activity
                        x: body.x + body.e + 12
                        y: body.y
                        width: body.width - 2 * (body.e + 12)
                        height: IslandStyle.pillHeight
                        opacity: island.expanded || island.tuckedNow || island.draggingSideways ? 0 : 1
                        visible: opacity > 0
                        Behavior on opacity { NumberAnimation { duration: island.expanded ? 90 : 260; easing.type: Easing.OutCubic } }

                        Connections {
                            target: island
                            function onActivityChanged() {
                                if (island.expanded) { liveActivity.shown = island.activity; return; }
                                swap.restart();
                            }
                        }
                        SequentialAnimation {
                            id: swap
                            ParallelAnimation {
                                NumberAnimation { target: liveContent; property: "opacity"; to: 0; duration: 90; easing.type: Easing.InCubic }
                                NumberAnimation { target: liveContent; property: "scale"; to: 0.86; duration: 90; easing.type: Easing.InCubic }
                            }
                            ScriptAction { script: liveActivity.shown = island.activity }
                            ParallelAnimation {
                                NumberAnimation { target: liveContent; property: "opacity"; to: 1; duration: 220; easing.type: Easing.OutCubic }
                                NumberAnimation {
                                    target: liveContent; property: "scale"; from: 0.7; to: 1
                                    duration: IslandStyle.popDuration
                                    easing.type: Easing.BezierSpline; easing.bezierCurve: IslandStyle.pop
                                }
                            }
                        }

                        Item {
                            id: liveContent
                            anchors.fill: parent
                            readonly property string kind: liveActivity.shown

                            // Media
                            ClippingRectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                width: 22; height: 22; radius: 6
                                color: IslandStyle.surfaceHigh
                                visible: liveContent.kind === "media"
                                Image {
                                    anchors.fill: parent
                                    source: island.player?.trackArtUrl ?? ""
                                    fillMode: Image.PreserveAspectCrop
                                    sourceSize: Qt.size(64, 64)
                                    asynchronous: true
                                }
                            }
                            // Current lyric line, between the cover and the equalizer.
                            StyledText {
                                id: lyricText
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.leftMargin: 32
                                anchors.right: parent.right
                                anchors.rightMargin: 30
                                visible: liveContent.kind === "media" && island.lyricsOn
                                horizontalAlignment: Text.AlignHCenter
                                text: island.lyricLine.length > 0 ? island.lyricLine : "♪"
                                elide: Text.ElideRight
                                color: IslandStyle.text
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                onTextChanged: lyricFade.restart()
                                NumberAnimation {
                                    id: lyricFade
                                    target: lyricText
                                    property: "opacity"
                                    from: 0.25; to: 1
                                    duration: 260
                                    easing.type: Easing.OutCubic
                                }
                            }
                            Equalizer {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.right: parent.right
                                visible: liveContent.kind === "media"
                                playing: island.player?.isPlaying ?? false
                            }

                            // Focus timer
                            MaterialSymbol {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                visible: liveContent.kind === "timer"
                                text: TimerService.pomodoroBreak ? "coffee" : "timer"
                                iconSize: 18
                                fill: 1
                                color: TimerService.pomodoroBreak ? IslandStyle.green : IslandStyle.orange
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.right: parent.right
                                visible: liveContent.kind === "timer"
                                text: island.timerText
                                color: TimerService.pomodoroBreak ? IslandStyle.green : IslandStyle.orange
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                                font.features: { "tnum": 1 }
                            }

                            // Volume and brightness: icon, segmented bar, value.
                            Item {
                                id: hud
                                anchors.fill: parent
                                visible: liveContent.kind === "volume" || liveContent.kind === "brightness"
                                readonly property bool isVolume: liveContent.kind === "volume"
                                readonly property bool muted: isVolume && (Audio.sink?.audio.muted ?? false)
                                readonly property real level: isVolume
                                    ? (muted ? 0 : Math.min(1, Audio.value))
                                    : (Brightness.getMonitorForScreen(win.screen)?.brightness ?? 0)

                                MaterialSymbol {
                                    id: hudIcon
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    text: hud.isVolume
                                        ? (hud.muted ? "volume_off" : hud.level < 0.01 ? "volume_mute" : hud.level < 0.5 ? "volume_down" : "volume_up")
                                        : (hud.level < 0.5 ? "brightness_5" : "brightness_7")
                                    iconSize: 18
                                    fill: 1
                                    color: IslandStyle.text
                                }
                                Row {
                                    id: segments
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: hudIcon.right
                                    anchors.leftMargin: 12
                                    anchors.right: hudValue.left
                                    anchors.rightMargin: 12
                                    readonly property int count: 16
                                    spacing: 3
                                    Repeater {
                                        model: segments.count
                                        Rectangle {
                                            required property int index
                                            // Ends exactly at the value shown.
                                            readonly property bool lit: index < Math.round(hud.level * segments.count)
                                            width: Math.max(1, (segments.width - (segments.count - 1) * segments.spacing) / segments.count)
                                            height: 6
                                            radius: 2
                                            color: lit ? IslandStyle.text : Qt.rgba(1, 1, 1, 0.16)
                                            Behavior on color { ColorAnimation { duration: 90 } }
                                        }
                                    }
                                }
                                StyledText {
                                    id: hudValue
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.right: parent.right
                                    width: 34
                                    horizontalAlignment: Text.AlignRight
                                    text: `${Math.round(hud.level * 100)}`
                                    color: IslandStyle.textSecondary
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    font.features: { "tnum": 1 }
                                }
                            }

                            // Charger connected
                            MaterialSymbol {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                visible: liveContent.kind === "charging"
                                text: "bolt"
                                iconSize: 18
                                fill: 1
                                color: IslandStyle.green
                            }
                            StyledText {
                                anchors.centerIn: parent
                                visible: liveContent.kind === "charging"
                                text: "Charging"
                                color: IslandStyle.text
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.right: parent.right
                                visible: liveContent.kind === "charging"
                                text: `${Math.round(Battery.percentage * 100)}%`
                                color: IslandStyle.green
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                font.features: { "tnum": 1 }
                            }

                            // Bluetooth device connected
                            MaterialSymbol {
                                id: btIcon
                                readonly property string kindIcon: island.transientData.device?.icon ?? ""
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                visible: liveContent.kind === "bluetooth"
                                text: kindIcon.includes("head") || kindIcon.includes("audio") ? "headphones" : "bluetooth"
                                iconSize: 18
                                fill: 1
                                color: IslandStyle.blue
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: btIcon.right
                                anchors.leftMargin: 10
                                anchors.right: btBattery.left
                                anchors.rightMargin: 10
                                visible: liveContent.kind === "bluetooth"
                                text: island.transientData.device?.name ?? "Connected"
                                elide: Text.ElideRight
                                color: IslandStyle.text
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }
                            StyledText {
                                id: btBattery
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.right: parent.right
                                visible: liveContent.kind === "bluetooth"
                                text: island.transientData.device?.batteryAvailable
                                    ? `${Math.round(island.transientData.device.battery * 100)}%` : "Connected"
                                color: IslandStyle.textSecondary
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                font.features: { "tnum": 1 }
                            }

                            // Download finished: click to keep it in the Tray
                            MaterialSymbol {
                                id: dlIcon
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                visible: liveContent.kind === "download"
                                text: island.transientData.icon ?? "download_done"
                                iconSize: 18
                                fill: 1
                                color: IslandStyle.green
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: dlIcon.right
                                anchors.leftMargin: 10
                                anchors.right: dlHint.left
                                anchors.rightMargin: 10
                                visible: liveContent.kind === "download"
                                text: (island.transientData.path ?? "").split("/").pop()
                                elide: Text.ElideMiddle
                                color: IslandStyle.text
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }
                            StyledText {
                                id: dlHint
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.right: parent.right
                                visible: liveContent.kind === "download"
                                text: "Add to Tray"
                                color: IslandStyle.textSecondary
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }

                            // Screen recording: blinking dot and running time. Click to stop.
                            Rectangle {
                                id: recDot
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.leftMargin: 4
                                visible: liveContent.kind === "recording"
                                width: 10; height: 10; radius: 5
                                color: IslandStyle.red
                                SequentialAnimation on opacity {
                                    running: recDot.visible
                                    loops: Animation.Infinite
                                    NumberAnimation { to: 0.3; duration: 700; easing.type: Easing.InOutSine }
                                    NumberAnimation { to: 1; duration: 700; easing.type: Easing.InOutSine }
                                }
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: recDot.right
                                anchors.leftMargin: 10
                                visible: liveContent.kind === "recording"
                                text: island.hovered ? "Click to stop" : "Recording"
                                color: IslandStyle.text
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.right: parent.right
                                visible: liveContent.kind === "recording"
                                text: scope.formatDuration(ScreenRecord.seconds)
                                color: IslandStyle.red
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                                font.features: { "tnum": 1 }
                            }

                            // A running job (notch-run) or download: what it is doing, and its
                            // elapsed time or size so far. "+N" when more run at once.
                            Item {
                                id: progressView
                                anchors.fill: parent
                                visible: liveContent.kind === "progress"
                                readonly property var job: IslandProgress.jobs[0] ?? null
                                readonly property int more: IslandProgress.jobs.length - 1
                                readonly property bool isDownload: job?.kind === "download"
                                property int tick: 0
                                Timer {
                                    interval: 1000
                                    repeat: true
                                    running: progressView.visible && !progressView.isDownload
                                    onTriggered: progressView.tick++
                                }
                                readonly property int elapsed: {
                                    progressView.tick;
                                    return Math.floor((Date.now() - (job?.started ?? Date.now())) / 1000);
                                }
                                MaterialSymbol {
                                    id: progressIcon
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    text: progressView.isDownload ? "download" : "autorenew"
                                    iconSize: 18
                                    fill: 1
                                    color: IslandStyle.blue
                                    RotationAnimator on rotation {
                                        running: progressView.visible && !progressView.isDownload
                                        from: 0; to: 360
                                        duration: 1100
                                        loops: Animation.Infinite
                                    }
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: progressIcon.right
                                    anchors.leftMargin: 10
                                    anchors.right: progressValue.left
                                    anchors.rightMargin: 10
                                    text: progressView.isDownload ? (progressView.job?.label ?? "")
                                        : (progressView.job?.detail || progressView.job?.label || "")
                                    elide: progressView.isDownload ? Text.ElideMiddle : Text.ElideRight
                                    color: IslandStyle.text
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                }
                                StyledText {
                                    id: progressValue
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.right: parent.right
                                    text: progressView.more > 0 ? `+${progressView.more}`
                                        : (progressView.job?.percent ?? -1) >= 0 ? `${progressView.job.percent}%`
                                        : progressView.isDownload ? (progressView.job?.detail ?? "")
                                        : scope.formatDuration(progressView.elapsed)
                                    color: IslandStyle.textSecondary
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    font.features: { "tnum": 1 }
                                }
                            }

                            // A job finished: tick or cross, how long it took.
                            MaterialSymbol {
                                id: doneIcon
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                visible: liveContent.kind === "progressDone"
                                text: island.transientData.ok ? "check_circle" : "error"
                                iconSize: 18
                                fill: 1
                                color: island.transientData.ok ? IslandStyle.green : IslandStyle.red
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: doneIcon.right
                                anchors.leftMargin: 10
                                anchors.right: doneValue.left
                                anchors.rightMargin: 10
                                visible: liveContent.kind === "progressDone"
                                text: island.transientData.label ?? ""
                                elide: Text.ElideRight
                                color: IslandStyle.text
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }
                            StyledText {
                                id: doneValue
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.right: parent.right
                                visible: liveContent.kind === "progressDone"
                                text: island.transientData.ok
                                    ? `Done · ${scope.formatDuration(island.transientData.seconds ?? 0)}` : "Failed"
                                color: island.transientData.ok ? IslandStyle.green : IslandStyle.red
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                font.features: { "tnum": 1 }
                            }

                            // Next calendar event: countdown, then "Now".
                            Item {
                                id: eventView
                                anchors.fill: parent
                                visible: liveContent.kind === "event"
                                readonly property var ev: scope.upcomingEvent
                                readonly property int minutes: ev ? Math.ceil((ev.start - scope.nowMs) / 60000) : 0
                                readonly property bool now: minutes <= 0
                                MaterialSymbol {
                                    id: eventIcon
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    text: "event"
                                    iconSize: 18
                                    fill: 1
                                    color: eventView.now ? IslandStyle.red : IslandStyle.orange
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: eventIcon.right
                                    anchors.leftMargin: 10
                                    anchors.right: eventWhen.left
                                    anchors.rightMargin: 10
                                    text: eventView.ev?.title ?? ""
                                    elide: Text.ElideRight
                                    color: IslandStyle.text
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                }
                                StyledText {
                                    id: eventWhen
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.right: parent.right
                                    text: eventView.now ? "Now" : `in ${eventView.minutes} min`
                                    color: eventView.now ? IslandStyle.red : IslandStyle.orange
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    font.features: { "tnum": 1 }
                                }
                            }

                            // Low battery (`battery.low` / `battery.critical`, while not charging)
                            MaterialSymbol {
                                id: batteryIcon
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                visible: liveContent.kind === "battery"
                                text: "battery_alert"
                                iconSize: 18
                                fill: 1
                                color: island.transientData.critical ? IslandStyle.red : IslandStyle.orange
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: batteryIcon.right
                                anchors.leftMargin: 10
                                visible: liveContent.kind === "battery"
                                text: island.transientData.critical ? "Battery critically low" : "Low battery"
                                color: IslandStyle.text
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.right: parent.right
                                visible: liveContent.kind === "battery"
                                text: `${Math.round(Battery.percentage * 100)}%`
                                color: island.transientData.critical ? IslandStyle.red : IslandStyle.orange
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                font.features: { "tnum": 1 }
                            }

                            // Wi-Fi / VPN change
                            MaterialSymbol {
                                id: netIcon
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                visible: liveContent.kind === "network"
                                text: island.transientData.icon ?? "wifi"
                                iconSize: 18
                                fill: 1
                                color: island.transientData.good ? IslandStyle.green : IslandStyle.orange
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: netIcon.right
                                anchors.leftMargin: 10
                                anchors.right: parent.right
                                visible: liveContent.kind === "network"
                                text: island.transientData.text ?? ""
                                elide: Text.ElideRight
                                color: IslandStyle.text
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }

                            // Sent to the phone (or why not)
                            MaterialSymbol {
                                id: shareIcon
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                visible: liveContent.kind === "shared"
                                text: island.transientData.ok ? "mobile_friendly" : "mobile_off"
                                iconSize: 18
                                fill: 1
                                color: island.transientData.ok ? IslandStyle.green : IslandStyle.orange
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: shareIcon.right
                                anchors.leftMargin: 10
                                anchors.right: parent.right
                                visible: liveContent.kind === "shared"
                                text: island.transientData.message ?? ""
                                elide: Text.ElideRight
                                color: IslandStyle.text
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }
                        }
                    }

                    // While dragging sideways: where the notch will land.
                    Row {
                        anchors.centerIn: body
                        spacing: 6
                        opacity: island.draggingSideways ? 1 : 0
                        visible: opacity > 0
                        Behavior on opacity { NumberAnimation { duration: 120 } }
                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: island.dragTarget === "left" ? "align_horizontal_left"
                                : island.dragTarget === "right" ? "align_horizontal_right" : "align_horizontal_center"
                            iconSize: 17
                            fill: 1
                            color: IslandStyle.blue
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: ({ left: "Left", center: "Centre", right: "Right" })[island.dragTarget]
                            color: IslandStyle.text
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                        }
                    }

                    // Activity line: Notchy's thin accent strip along the bottom of the closed
                    // notch, filled to the progress of what it shows (song, timer, volume, job).
                    Rectangle {
                        id: activityLine
                        readonly property real progress: {
                            switch (island.activity) {
                            case "media": return island.player && island.player.length > 0 ? island.player.position / island.player.length : -1;
                            case "timer": return 1 - TimerService.pomodoroSecondsLeft / Math.max(1, TimerService.pomodoroLapDuration);
                            case "volume": return (Audio.sink?.audio.muted ?? false) ? 0 : Math.min(1, Audio.value);
                            case "brightness": return Brightness.getMonitorForScreen(win.screen)?.brightness ?? -1;
                            case "progress": return (IslandProgress.jobs[0]?.percent ?? -1) >= 0 ? IslandProgress.jobs[0].percent / 100 : -1;
                            case "recording": return 1;
                            default: return -1;
                            }
                        }
                        readonly property bool shown: (scope.opts.appearance.activityLine ?? false) && !island.expanded && !island.tuckedNow && !body.card && progress >= 0
                        x: body.x + body.radius
                        y: body.y + body.height - 3
                        width: Math.max(0, (body.width - 2 * body.radius) * Math.min(1, progress))
                        height: 2
                        radius: 1
                        color: island.activity === "recording" ? IslandStyle.red
                            : island.activity === "timer" ? (TimerService.pomodoroBreak ? IslandStyle.green : IslandStyle.orange)
                            : IslandStyle.blue
                        opacity: shown ? 0.9 : 0
                        visible: opacity > 0
                        Behavior on opacity { NumberAnimation { duration: 200 } }
                        Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
                    }
                    // Media position only moves when asked; ask once a second while the line shows it.
                    Timer {
                        interval: 1000
                        repeat: true
                        running: activityLine.shown && island.activity === "media" && (island.player?.isPlaying ?? false)
                        onTriggered: island.player?.positionChanged()
                    }

                    // Side bubble: the second activity breaks off the notch and floats beside it,
                    // then slides back in when it is the only one left.
                    Rectangle {
                        id: bubble
                        readonly property real size: IslandStyle.pillHeight
                        readonly property bool out: !island.expanded && !island.tuckedNow && island.bubbleActivity.length > 0
                        // How far it reaches past the pill.
                        readonly property real extent: out ? size + 6 : 0
                        property string kind: ""
                        Binding on kind {
                            when: island.bubbleActivity.length > 0
                            value: island.bubbleActivity
                        }
                        width: size
                        height: size
                        radius: size / 2
                        color: IslandStyle.base
                        y: body.y
                        x: out ? body.x + body.width + 6 : body.x + body.width - size - 2
                        scale: out ? 1 : 0.6
                        opacity: out ? 1 : 0
                        visible: opacity > 0
                        z: -0.5
                        Behavior on x {
                            NumberAnimation {
                                duration: bubble.out ? IslandStyle.popDuration + 80 : 240
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: bubble.out ? IslandStyle.pop : IslandStyle.settleClose
                            }
                        }
                        Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                        Behavior on opacity { NumberAnimation { duration: bubble.out ? 160 : 200 } }

                        ClippingRectangle {
                            anchors.centerIn: parent
                            width: 22; height: 22; radius: 11
                            color: IslandStyle.surfaceHigh
                            visible: bubble.kind === "media"
                            Image {
                                anchors.fill: parent
                                source: island.player?.trackArtUrl ?? ""
                                fillMode: Image.PreserveAspectCrop
                                sourceSize: Qt.size(64, 64)
                                asynchronous: true
                            }
                        }
                        MaterialSymbol {
                            anchors.centerIn: parent
                            visible: bubble.kind === "timer"
                            text: TimerService.pomodoroBreak ? "coffee" : "timer"
                            iconSize: 17
                            fill: 1
                            color: TimerService.pomodoroBreak ? IslandStyle.green : IslandStyle.orange
                        }
                        MaterialSymbol {
                            anchors.centerIn: parent
                            visible: bubble.kind === "event"
                            text: "event"
                            iconSize: 17
                            fill: 1
                            color: IslandStyle.orange
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            visible: bubble.kind === "recording"
                            width: 10; height: 10; radius: 5
                            color: IslandStyle.red
                        }
                        MaterialSymbol {
                            anchors.centerIn: parent
                            visible: bubble.kind === "progress"
                            text: (IslandProgress.jobs[0]?.kind ?? "") === "download" ? "download" : "autorenew"
                            iconSize: 17
                            fill: 1
                            color: IslandStyle.blue
                        }
                    }

                    // Privacy dots in a small black capsule left of the notch, mirroring the bubble.
                    Rectangle {
                        id: privacyPill
                        readonly property bool out: scope.opts.activities.privacyDots && privacyDots.active
                        readonly property real extent: out ? width + 6 : 0
                        width: privacyDots.implicitWidth + 16
                        height: 20
                        radius: height / 2
                        color: IslandStyle.base
                        x: body.x - width - 6
                        // Stays put when the notch is tucked away: mic and camera use should always show.
                        y: IslandStyle.topGap + (IslandStyle.pillHeight - height) / 2
                        opacity: out ? 1 : 0
                        scale: out ? 1 : 0.6
                        visible: opacity > 0
                        Behavior on opacity { NumberAnimation { duration: 200 } }
                        Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                        PrivacyDots {
                            id: privacyDots
                            anchors.centerIn: parent
                        }
                    }

                    // Notification card on the closed notch; clipped to the pill while it grows.
                    Item {
                        x: body.x
                        y: body.y
                        width: body.width
                        height: body.height
                        clip: true
                        opacity: body.card ? 1 : 0
                        visible: opacity > 0
                        Behavior on opacity { NumberAnimation { duration: body.card ? 220 : 110; easing.type: Easing.OutCubic } }
                        NotificationCard {
                            id: notifCard
                            width: parent.width
                            notif: island.lastNotif
                            hovered: island.hovered
                            onCloseRequested: island.flashKind = ""
                            onReplyingChanged: {
                                if (!replying && !island.hovered && island.flashKind === "notification") {
                                    transientTimer.interval = 2500;
                                    transientTimer.restart();
                                }
                            }
                        }
                    }

                    // ───────────────────── Expanded pages ─────────────────────
                    Item {
                        id: pageViewport
                        x: body.x + body.e
                        y: body.y
                        width: Math.max(0, body.width - 2 * body.e)
                        height: body.height
                        clip: true

                        Item {
                            id: pages
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: island.padTop
                            width: island.currentPage.implicitWidth
                            height: island.currentPage.implicitHeight

                            opacity: island.expanded ? 1 : 0
                            scale: island.expanded ? 1 : 0.94
                            visible: opacity > 0
                            transformOrigin: Item.Top
                            Behavior on opacity {
                                NumberAnimation {
                                    duration: island.expanded ? 300 : 120
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: IslandStyle.fade
                                }
                            }
                            Behavior on scale { animation: morph.createObject(this) }

                            // Blur in while the panel springs open.
                            // Allocate the blur buffer during the 90 ms hover delay, so the first
                            // frames of the spring don't hitch on it.
                            layer.enabled: openTimer.running || (opacity > 0 && opacity < 1)
                            layer.effect: MultiEffect {
                                blurEnabled: true
                                blurMax: 16
                                blur: 1 - pages.opacity
                            }

                            NookPage {
                                id: nookPage
                                shown: island.currentTab === "nook"
                                active: island.expanded && shown
                                onOpenTab: tab => island.currentTab = tab
                            }
                            MusicPage { id: musicPage; shown: island.currentTab === "music"; active: island.expanded && shown }
                            CalendarPage { id: calendarPage; shown: island.currentTab === "calendar"; active: island.expanded && shown }
                            TrayPage {
                                id: trayPage
                                shown: island.currentTab === "tray"
                                active: island.expanded && shown
                                dragging: dropArea.containsDrag
                                dragX: dropArea.containsDrag ? dropArea.mapToItem(trayPage, dropArea.drag.x, dropArea.drag.y).x : -1
                            }
                            NotesPage { id: notesPage; shown: island.currentTab === "notes"; active: island.expanded && shown }
                            MirrorPage { id: mirrorPage; shown: island.currentTab === "mirror"; active: island.expanded && shown }
                            SettingsPage { id: settingsPage; shown: island.currentTab === "settings"; active: island.expanded && shown }
                        }
                    }

                    // ──────────────────────── Tab strip ────────────────────────
                    Rectangle {
                        id: tabStrip
                        anchors.horizontalCenter: body.horizontalCenter
                        y: body.y + body.height + 8
                        implicitWidth: tabRow.implicitWidth + 8
                        implicitHeight: 36
                        radius: height / 2
                        // Glass dock under the open notch.
                        color: "transparent"
                        GlassBackdrop {
                            anchors.fill: parent
                            radius: parent.radius
                            opacity: IslandStyle.glass ? IslandStyle.glassStrength : 0
                            visible: opacity > 0
                            screenX: island.windowScreenX + tabStrip.x
                            screenY: tabStrip.y
                            screenWidth: win.screen?.width ?? 1920
                            screenHeight: win.screen?.height ?? 1080
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: parent.radius
                            color: IslandStyle.dock
                            border.width: 1
                            border.color: IslandStyle.glassRim
                        }
                        // Fades only (no scale), so its blurred backdrop stays aligned with the panel's.
                        // Hidden with a single tab: one button would do nothing.
                        opacity: island.expanded && scope.tabList.length > 1 ? 1 : 0
                        visible: opacity > 0
                        Behavior on opacity { NumberAnimation { duration: island.expanded ? 280 : 100; easing.type: Easing.OutCubic } }

                        Row {
                            id: tabRow
                            anchors.centerIn: parent
                            spacing: 2

                            Repeater {
                                model: scope.tabList
                                delegate: MouseArea {
                                    id: tabButton
                                    required property var modelData
                                    readonly property bool current: island.currentTab === modelData.id
                                    implicitHeight: 28
                                    implicitWidth: current ? tabContent.implicitWidth + 22 : 34
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: island.currentTab = modelData.id
                                    Accessible.role: Accessible.PageTab
                                    Accessible.name: modelData.label
                                    Behavior on implicitWidth { animation: morph.createObject(this) }

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: height / 2
                                        color: tabButton.current ? IslandStyle.surfaceHigher
                                            : tabButton.containsMouse ? Qt.rgba(1, 1, 1, 0.07) : "transparent"
                                        Behavior on color { ColorAnimation { duration: 140 } }
                                    }
                                    Row {
                                        id: tabContent
                                        anchors.centerIn: parent
                                        spacing: 6
                                        clip: true
                                        MaterialSymbol {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: tabButton.modelData.icon
                                            iconSize: 17
                                            fill: 1
                                            color: tabButton.current ? IslandStyle.text : IslandStyle.textSecondary
                                        }
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: tabButton.current
                                            text: tabButton.modelData.label
                                            color: IslandStyle.text
                                            font.pixelSize: 12
                                            font.weight: Font.DemiBold
                                        }
                                    }
                                    StyledToolTip {
                                        text: tabButton.modelData.label
                                        extraVisibleCondition: tabButton.containsMouse && !tabButton.current
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // `qs -c notchy ipc call notchy toggle` / `open settings` / `paste`
    IpcHandler {
        target: "notchy"
        function toggle(): void { scope.request("", true); }
        function open(tab: string): void { scope.request(tab, false); }
        function paste(): void { scope.pasteRequested(); }
    }

    // Hyprland: bind = SUPER, N, global, notchy:toggle
    GlobalShortcut {
        appid: "notchy"
        name: "toggle"
        description: "Opens or closes the notch"
        onPressed: scope.request("", true)
    }

    // Bind to Ctrl+V as a non-consuming bind (Hyprland: bindn = CTRL, V, global, notchy:paste),
    // so normal paste still works.
    GlobalShortcut {
        appid: "notchy"
        name: "paste"
        description: "Saves the clipboard item to the island's Files Tray when the pointer is on the island"
        onPressed: scope.pasteRequested()
    }
}
