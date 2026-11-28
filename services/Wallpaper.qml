pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.common

/**
 * The image the glass shows: `appearance.wallpaperPath`, or, when that is empty, whatever
 * swww / awww or hyprpaper is displaying (asked once a minute). Empty when neither is known,
 * and the panel then stays solid.
 */
Singleton {
    id: root

    readonly property string configured: (Config.options.appearance.wallpaperPath ?? "").trim()
        .replace(/^file:\/\//, "").replace(/^~(?=\/)/, Paths.home)
    property string detected: ""
    readonly property string path: configured.length > 0 ? configured : detected

    Process {
        id: probe
        command: ["sh", "-c",
            "for q in swww awww; do command -v $q >/dev/null || continue; " +
            "p=$($q query 2>/dev/null | sed -n 's/.*image: //p' | head -n1); " +
            "[ -n \"$p\" ] && { echo \"$p\"; exit 0; }; done; " +
            "command -v hyprctl >/dev/null && hyprctl hyprpaper listactive 2>/dev/null | sed -n 's/^[^=]*= *//p' | head -n1"]
        stdout: StdioCollector {
            onStreamFinished: root.detected = text.trim().split("\n")[0] ?? ""
        }
    }
    Timer {
        interval: 60000
        repeat: true
        running: root.configured.length === 0
        triggeredOnStart: true
        onTriggered: if (!probe.running) probe.running = true
    }
}
