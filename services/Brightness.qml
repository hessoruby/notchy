pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.common

/**
 * Laptop screen brightness (0..1) from /sys/class/backlight, read only.
 * sysfs doesn't announce changes, so the value is re-read every 300 ms while the
 * brightness pop-up is enabled and a backlight exists.
 */
Singleton {
    id: root

    property string device: ""          // e.g. /sys/class/backlight/intel_backlight
    property real maxBrightness: 0
    property real brightness: 0

    // Same shape the island asks for; external monitors are not tracked.
    function getMonitorForScreen(screen): var {
        return root.device.length > 0 ? root : null;
    }

    Process {
        id: find
        running: true
        command: ["sh", "-c", "d=$(ls -d /sys/class/backlight/* 2>/dev/null | head -n1); [ -n \"$d\" ] && printf '%s\\n%s\\n' \"$d\" \"$(cat \"$d/max_brightness\")\""]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                if (lines.length < 2) return;
                root.maxBrightness = parseFloat(lines[1]) || 0;
                root.device = lines[0];
            }
        }
    }

    FileView {
        id: current
        path: root.device.length > 0 ? `${root.device}/brightness` : ""
        printErrors: false
        onLoaded: {
            if (root.maxBrightness <= 0) return;
            const v = Math.max(0, Math.min(1, parseFloat(text()) / root.maxBrightness));
            if (Math.abs(v - root.brightness) > 0.001) root.brightness = v;
        }
    }
    Timer {
        interval: 300
        repeat: true
        running: root.device.length > 0 && Config.options.activities.brightness
        onTriggered: current.reload()
    }
}
