pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.common
import qs.common.functions

/**
 * Files parked on the dynamic island's tray. Stores absolute paths only;
 * the files themselves are never copied or moved.
 */
Singleton {
    id: root

    property list<string> files: []
    readonly property string filePath: FileUtils.trimFileProtocol(`${Paths.state}/user/notch-shelf.json`)

    function add(urls): void {
        const next = files.slice();
        for (const u of urls) {
            const raw = FileUtils.trimFileProtocol(u.toString());
            let path = raw;
            try { path = decodeURIComponent(raw); } catch (e) {} // a stray % must not drop the whole batch
            if (path.length > 0 && !next.includes(path)) next.push(path);
        }
        files = next;
        save();
    }

    // Plain absolute paths (no URL decoding), e.g. from the clipboard-save script.
    function addPaths(paths): void {
        const next = files.slice();
        for (const p of paths) {
            if (p.length > 0 && p.startsWith("/") && !next.includes(p)) next.push(p);
        }
        files = next;
        save();
    }

    function remove(path: string): void {
        files = files.filter(f => f !== path);
        save();
    }

    function clear(): void {
        files = [];
        save();
    }

    function open(path: string): void {
        Quickshell.execDetached(["xdg-open", path]);
    }

    function reveal(path: string): void {
        Quickshell.execDetached(["xdg-open", path.substring(0, path.lastIndexOf("/")) || "/"]);
    }

    function save(): void {
        shelfFile.setText(JSON.stringify(files));
    }

    FileView {
        id: shelfFile
        path: root.filePath
        blockLoading: true
        printErrors: false // A missing file just means an empty tray.
        onLoaded: {
            try {
                const parsed = JSON.parse(text());
                if (Array.isArray(parsed)) root.files = parsed.filter(p => typeof p === "string");
            } catch (e) {
                root.files = [];
            }
        }
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound) root.files = [];
        }
    }
}
