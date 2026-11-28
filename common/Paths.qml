pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

/**
 * Where Notchy keeps its files. Plain paths (no file://), following the XDG base directories.
 *   config  ~/.config/notchy          config.json
 *   state   ~/.local/state/notchy     tray, calendar, to-dos, notes
 *   cache   ~/.cache/notchy           notification history
 */
Singleton {
    id: root

    function env(name: string, fallback: string): string {
        const v = Quickshell.env(name);
        return (v && v.length > 0) ? v : fallback;
    }

    readonly property string home: env("HOME", "/tmp")
    readonly property string config: `${env("XDG_CONFIG_HOME", home + "/.config")}/notchy`
    readonly property string state: `${env("XDG_STATE_HOME", home + "/.local/state")}/notchy`
    readonly property string cache: `${env("XDG_CACHE_HOME", home + "/.cache")}/notchy`
    readonly property string downloads: env("XDG_DOWNLOAD_DIR", home + "/Downloads")
    readonly property string scriptPath: Quickshell.shellPath("scripts")

    readonly property string todoPath: `${state}/user/todo.json`
    readonly property string notesPath: `${state}/user/notes.txt`
    readonly property string notificationsPath: `${cache}/notifications.json`
}
