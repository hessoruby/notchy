pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Notchy's settings, kept in ~/.config/notchy/config.json.
 * Missing keys get the defaults below, and the file is written back with every key, so it
 * doubles as documentation. Edits to the file apply live; so do changes from the Settings tab.
 */
Singleton {
    id: root

    property alias options: adapter
    property bool ready: false
    readonly property string path: `${Paths.config}/config.json`

    Timer { id: reloadTimer; interval: 50; onTriggered: file.reload() }
    Timer { id: writeTimer; interval: 50; onTriggered: file.writeAdapter() }

    // First run: create the folders, then write the defaults.
    Process {
        id: createDir
        command: ["mkdir", "-p", Paths.config, Paths.state + "/user", Paths.cache]
        onExited: {
            lockDown.running = true;
            file.writeAdapter();
        }
    }
    // Notes, to-dos, events, the tray and notification history are private: only you may read
    // them (700). Run at every start, so folders made by an older version get fixed too.
    Process {
        id: lockDown
        command: ["sh", "-c", "for d; do [ -d \"$d\" ] && chmod 700 \"$d\"; done; [ -d \"$2/user\" ] && chmod -R go-rwx \"$2\" \"$3\"; exit 0",
            "sh", Paths.config, Paths.state, Paths.cache]
    }
    Component.onCompleted: lockDown.running = true

    FileView {
        id: file
        path: root.path
        watchChanges: true
        onFileChanged: reloadTimer.restart()
        onAdapterUpdated: writeTimer.restart()
        onLoaded: {
            // Once per run, write the file back so keys it lacks (new options, a hand-trimmed
            // file) appear with their defaults. Only once: our own write triggers a reload.
            if (!root.ready) writeTimer.restart();
            root.ready = true;
        }
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound) createDir.running = true;
            root.ready = true;
        }

        JsonAdapter {
            id: adapter

            // Where the notch sits. It floats above any bar and reserves no space.
            property JsonObject position: JsonObject {
                property string anchor: "center"   // "left", "center" or "right"
                property int offsetY: 3             // gap from the top edge, in px (raise it to sit below a bar)
                property int marginX: 16            // gap from the side edge for "left" and "right"
                property list<string> screens: []   // monitor names, e.g. ["eDP-1"]; empty = every monitor
                property bool tucked: false         // slid up behind the screen edge (drag the notch up / down)
            }

            property JsonObject appearance: JsonObject {
                property int pillHeight: 34         // closed notch height, 24 - 56 px
                property int idleWidth: 196         // closed notch width with nothing playing
                property int pillRadius: 17         // corner radius of the closed notch (half the height = capsule)
                property int expandedRadius: 28     // corner radius of the open panel
                property string background: "#000000"   // notch colour, #rrggbb
                property bool activityLine: false   // thin progress strip along the bottom of the closed notch
                property bool glass: true           // open panel turns to frosted glass over the wallpaper
                property string wallpaperPath: ""   // image shown blurred through the glass; empty = from swww / hyprpaper, else solid
                property string fontFamily: ""      // empty = system default
                property string iconFont: "Material Symbols Rounded"
                property string accent: "#0a84ff"   // highlight colour, any CSS colour
            }

            property JsonObject behavior: JsonObject {
                property bool openOnHover: true     // off = click (or scroll down) to open
                property int hoverOpenDelay: 160    // ms
                property int closeDelay: 380        // ms
                property bool hideInFullscreen: true   // Hyprland only
                property bool gestures: true        // scroll down to open, sideways to skip tracks
            }

            // Tabs in the open panel, in this order. Remove one to hide it.
            property list<string> tabs: ["nook", "music", "calendar", "tray", "notes", "mirror", "settings"]

            property JsonObject notifications: JsonObject {
                // Off by default: only one program can own notifications, and many setups
                // already run mako, dunst or swaync. Turn this on only without one of those.
                property bool enabled: false
                property int timeout: 6000          // ms a card stays up
                property int width: 420
                property bool showOverFullscreen: false   // critical ones always show
            }

            property JsonObject activities: JsonObject {
                property bool volume: true          // volume and brightness pop-ups
                property bool brightness: true
                property bool bluetooth: true       // device connected
                property bool charging: true
                property bool downloads: true       // progress and "finished" for ~/Downloads
                property bool jobs: true            // `notch-run` commands
                property bool recording: true       // wf-recorder running
                property bool privacyDots: true     // mic / camera / screen share in use
                property bool calendar: true        // countdown to the next event
                property bool network: true         // Wi-Fi and VPN changes
                property bool battery: true         // low and critical battery
                property bool media: true
            }

            property JsonObject battery: JsonObject {
                property int low: 20
                property int critical: 10
            }

            property JsonObject network: JsonObject {
                // Network devices to ignore (prefixes), e.g. an always-on mesh like "tailscale".
                property list<string> ignoreInterfaces: ["tailscale", "zt"]
            }

            property JsonObject media: JsonObject {
                property bool filterDuplicatePlayers: true
                // Off by default: shows the current lyric line in the closed notch by sending the
                // playing track's title, artist, album and length to lrclib.net.
                property bool lyricsInPill: false
            }

            property JsonObject timer: JsonObject {
                property int focus: 1500            // seconds
                property int breakTime: 300
                property int longBreak: 900
                property int cyclesBeforeLongBreak: 4
            }

            property JsonObject phone: JsonObject {
                // Drop files on the Tray's phone zone to send them with KDE Connect (kdeconnect-cli).
                property bool enabled: true
            }

            // Up to four buttons on the Nook page. Each has a name, a Material Symbols icon, and
            // either a "url" (opened with xdg-open) or a "command" (run with sh -c).
            property list<var> links: [
                { "name": "Files", "icon": "folder", "command": "xdg-open \"$HOME\"" },
                { "name": "Downloads", "icon": "download", "command": "xdg-open \"${XDG_DOWNLOAD_DIR:-$HOME/Downloads}\"" },
                { "name": "Terminal", "icon": "terminal", "command": "${TERMINAL:-xterm}" },
                { "name": "Web", "icon": "public", "url": "https://duckduckgo.com" }
            ]
        }
    }
}
