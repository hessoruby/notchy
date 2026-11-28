pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.common
import qs.common.functions

/**
 * Sends files to the phone through KDE Connect (kdeconnect-cli).
 * The phone needs the KDE Connect app, paired with this laptop and on the same network.
 */
Singleton {
    id: root

    // First reachable paired device, refreshed when a drag starts.
    property string deviceName: ""
    readonly property bool busy: sender.running
    signal result(bool ok, string message)

    function refresh(): void {
        if (!lister.running) lister.running = true;
    }

    // False when nothing was sent: no file paths, or the last send is still running.
    function send(urls): bool {
        const paths = [];
        for (const u of urls) {
            const raw = FileUtils.trimFileProtocol(u.toString());
            let path = raw;
            try { path = decodeURIComponent(raw); } catch (e) {}
            if (path.startsWith("/")) paths.push(path);
        }
        if (paths.length === 0 || sender.running) return false;
        sender.count = paths.length;
        sender.command = ["sh", "-c",
            "id=$(kdeconnect-cli -a --id-only 2>/dev/null | head -n1); " +
            "[ -n \"$id\" ] || { echo NONE; exit 0; }; " +
            "name=$(kdeconnect-cli -a --id-name-only 2>/dev/null | head -n1 | cut -d' ' -f2-); " +
            "for f; do kdeconnect-cli -d \"$id\" --share \"$f\" >/dev/null 2>&1 || { echo \"FAIL $name\"; exit 0; }; done; " +
            "echo \"OK $name\"",
            "sh"].concat(paths);
        sender.running = true;
        return true;
    }

    Process {
        id: lister
        command: ["sh", "-c", "kdeconnect-cli -a --id-name-only 2>/dev/null | head -n1 | cut -d' ' -f2-"]
        stdout: StdioCollector {
            onStreamFinished: root.deviceName = text.trim()
        }
    }

    Process {
        id: sender
        property int count: 0
        stdout: StdioCollector {
            onStreamFinished: {
                const out = text.trim();
                const files = sender.count === 1 ? "1 file" : `${sender.count} files`;
                if (out.startsWith("OK")) {
                    root.deviceName = out.slice(3);
                    root.result(true, `Sent ${files} to ${root.deviceName || "phone"}`);
                } else if (out.startsWith("FAIL")) {
                    root.result(false, `Couldn't send to ${out.slice(5) || "phone"}`);
                } else {
                    root.deviceName = "";
                    root.result(false, "No phone connected");
                }
            }
        }
    }

    Component.onCompleted: if (Config.options.phone.enabled) refresh()
}
