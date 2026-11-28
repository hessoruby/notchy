pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.common
import "IslandCalendarLogic.js" as Logic

/** Local events and reminders. Loaded by the shell, independent of the open tab. */
Singleton {
    id: root
    property var events: []
    property bool ready: false
    property string error: ""
    property string filePath: Paths.state + "/user/island-calendar.json"
    property bool _loaded: false
    property bool _saveSucceeded: false
    property string _sendingId: ""
    property var _delivered: ({})

    function load() {
        if (_loaded) return;
        _loaded = true;
        storage.path = filePath;
    }
    function eventsForDate(date) {
        return Logic.eventsForDate(events, date);
    }
    function _save(next) {
        _saveSucceeded = false;
        storage.setText(JSON.stringify(next));
        if (!_saveSucceeded) return false;
        events = next;
        error = "";
        return true;
    }
    function addEvent(date, title, timeText, reminderMinutes) {
        if (!ready) { error = "Calendar storage is not ready."; return false; }
        try {
            const now = Date.now();
            const event = Logic.createEvent(date, title, timeText, reminderMinutes, now,
                now.toString(36) + "-" + Math.random().toString(36).slice(2));
            const next = events.concat([event]).sort((a, b) => a.start - b.start);
            if (!_save(next)) return false;
            Qt.callLater(checkReminders);
            return true;
        } catch (e) { error = e.message; return false; }
    }
    function removeEvent(id) {
        if (!ready) { error = "Calendar storage is not ready."; return false; }
        return _save(events.filter(e => e.id !== id));
    }
    function _markNotified(id) {
        return _save(events.map(e => e.id === id ? Object.assign({}, e, {notified: true}) : e));
    }
    function checkReminders() {
        if (!ready || notification.running) return;
        // A failed process launch has no exited signal. Retry on the next tick.
        _sendingId = "";
        const now = Date.now();
        for (const event of events) {
            if (!Logic.reminderDue(event, now)) continue;
            if (_delivered[event.id]) {
                if (!_markNotified(event.id)) return;
                continue;
            }
            _sendingId = event.id;
            const time = Qt.locale().toString(new Date(event.start), "ddd d MMM, HH:mm");
            notification.command = ["notify-send", "--app-name=Island Calendar", "--icon=office-calendar",
                "--urgency=normal", "--", "Calendar reminder", Logic.escapeMarkup(event.title) + "\n" + time];
            notification.running = true;
            return;
        }
    }

    FileView {
        id: storage
        path: ""
        atomicWrites: true
        blockWrites: true
        printErrors: false
        onLoaded: {
            try {
                root.events = Logic.parseEvents(storage.text());
                root.ready = true;
                root.error = "";
                Qt.callLater(root.checkReminders);
            } catch (e) {
                root.ready = false;
                root.error = "Could not read saved events. The existing file has been kept.";
            }
        }
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound) {
                root.events = [];
                root.ready = true;
                root.error = "";
            } else {
                root.error = "Could not open calendar storage.";
                root.ready = false;
            }
        }
        onSaved: root._saveSucceeded = true
        onSaveFailed: error => {
            root._saveSucceeded = false;
            root.error = "Could not save events. Check available disk space and folder permissions, then try again.";
        }
    }
    Process {
        id: notification
        onExited: (exitCode, exitStatus) => {
            const id = root._sendingId;
            root._sendingId = "";
            if (exitCode === 0 && exitStatus === 0 && id) {
                root._delivered[id] = true;
                if (root._markNotified(id)) Qt.callLater(root.checkReminders);
            } else {
                root.error = "A reminder could not be shown. Retrying shortly.";
            }
        }
    }
    Timer {
        interval: 15000
        repeat: true
        running: root.ready
        onTriggered: root.checkReminders()
    }
}
