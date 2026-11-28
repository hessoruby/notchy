pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.common

/** Every tab Notchy has, and the ones `tabs` in the config shows, in that order. */
Singleton {
    id: root

    readonly property var all: [
        { id: "nook", icon: "home", label: "Nook" },
        { id: "music", icon: "play_arrow", label: "Music" },
        { id: "calendar", icon: "calendar_month", label: "Calendar" },
        { id: "tray", icon: "inbox", label: "Tray" },
        { id: "notes", icon: "checklist", label: "Notes" },
        { id: "mirror", icon: "photo_camera_front", label: "Mirror" },
        { id: "settings", icon: "tune", label: "Settings" }
    ]
    function find(id: string): var {
        return all.find(t => t.id === id) ?? null;
    }

    // Unknown or repeated names are skipped; an empty list still shows Nook and Settings.
    readonly property var shown: {
        const ids = [];
        for (const id of (Config.options.tabs ?? [])) if (find(id) && !ids.includes(id)) ids.push(id);
        if (ids.length === 0) ids.push("nook", "settings");
        return ids.map(id => find(id));
    }
    readonly property var shownIds: shown.map(t => t.id)

    function setShown(ids: var): void {
        Config.options.tabs = ids.filter(id => find(id));
    }
    // Never hides the last tab, so the panel can't end up empty.
    function toggle(id: string): void {
        const ids = shownIds.slice();
        const i = ids.indexOf(id);
        if (i >= 0) ids.splice(i, 1); else ids.push(id);
        if (ids.length === 0) return;
        setShown(ids);
    }
    function move(id: string, delta: int): void {
        const ids = shownIds.slice();
        const i = ids.indexOf(id);
        const j = i + delta;
        if (i < 0 || j < 0 || j >= ids.length) return;
        ids.splice(i, 1);
        ids.splice(j, 0, id);
        setShown(ids);
    }
}
