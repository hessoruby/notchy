pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Watches wf-recorder however it was started (the record.sh keybinds or a terminal).
 * `seconds` follows the recorder's own start time; `path` is the file it writes.
 */
Singleton {
    id: root

    property bool recording: false
    property int seconds: 0
    property string path: ""
    // wf-recorder exited; the file at `path` is complete.
    signal finished(string path)

    // SIGINT lets wf-recorder finish writing the file (record.sh then removes its audio mix).
    function stop(): void {
        Quickshell.execDetached(["pkill", "-INT", "-x", "wf-recorder"]);
    }

    function apply(text: string): void {
        const lines = text.split("\n").filter(l => l.length > 0);
        if (lines.length < 3) {
            if (recording) {
                recording = false;
                finished(path);
            }
            return;
        }
        const elapsed = parseInt(lines[0]) || 0;
        const cwd = lines[1];
        const argv = lines.slice(2);
        const fi = argv.indexOf("-f");
        let file = fi >= 0 ? (argv[fi + 1] ?? "") : (argv.find(a => a.startsWith("--file="))?.slice(7) ?? "");
        if (file.length > 0 && !file.startsWith("/")) file = cwd + "/" + file.replace(/^\.\//, "");
        path = file;
        if (!recording || Math.abs(elapsed - seconds) > 1) seconds = elapsed;
        recording = true;
    }

    Process {
        id: poll
        // Elapsed seconds, working directory, then argv one per line. Prints nothing when idle.
        command: ["sh", "-c", "p=$(pgrep -x -o wf-recorder) || exit 0; ps -o etimes= -p \"$p\" | tr -d ' '; readlink \"/proc/$p/cwd\"; tr '\\0' '\\n' < \"/proc/$p/cmdline\""]
        stdout: StdioCollector {
            onStreamFinished: root.apply(text)
        }
    }
    Timer {
        interval: 2000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!poll.running) poll.running = true
    }
    // Smooth seconds between polls.
    Timer {
        interval: 1000
        running: root.recording
        repeat: true
        onTriggered: root.seconds++
    }
}
