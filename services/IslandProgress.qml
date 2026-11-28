pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Long-running jobs shown live in the dynamic island: commands wrapped in `notch-run`
 * (pacman, builds) and browser downloads into ~/Downloads.
 *
 * A job is { id, label, detail, percent (-1 = unknown), kind ("run" | "download"), started, touched }.
 * Run jobs send a heartbeat; one that goes quiet (its terminal was closed) is dropped.
 */
Singleton {
    id: root

    property var jobs: []
    signal done(string label, bool ok, int seconds)

    function indexOf(id: string): int {
        return jobs.findIndex(j => j.id === id);
    }

    function begin(id: string, label: string, kind: string): void {
        const now = Date.now();
        const next = jobs.filter(j => j.id !== id);
        next.push({ id: id, label: label, detail: "", percent: -1, kind: kind || "run", started: now, touched: now });
        jobs = next;
    }

    function update(id: string, percent: int, detail: string): void {
        const i = indexOf(id);
        if (i < 0) return;
        const next = jobs.slice();
        next[i] = Object.assign({}, next[i], {
            percent: percent,
            detail: detail.length > 0 ? detail : next[i].detail,
            touched: Date.now()
        });
        jobs = next;
    }

    function finish(id: string, code: int): void {
        const i = indexOf(id);
        if (i < 0) return;
        const job = jobs[i];
        jobs = jobs.filter(j => j.id !== id);
        done(job.label, code === 0, Math.round((Date.now() - job.started) / 1000));
    }

    // Drop without a "done" flash (the download watcher shows its own).
    function remove(id: string): void {
        if (indexOf(id) >= 0) jobs = jobs.filter(j => j.id !== id);
    }

    Timer {
        interval: 20000
        running: root.jobs.length > 0
        repeat: true
        onTriggered: {
            const now = Date.now();
            const alive = root.jobs.filter(j => j.kind !== "run" || now - j.touched < 60000);
            if (alive.length !== root.jobs.length) root.jobs = alive;
        }
    }

    IpcHandler {
        target: "islandProgress"
        function begin(id: string, label: string): void { root.begin(id, label, "run"); }
        function update(id: string, percent: int, detail: string): void { root.update(id, percent, detail); }
        function end(id: string, code: int): void { root.finish(id, code); }
    }
}
