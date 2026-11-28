pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.common
import qs.common.widgets

/**
 * Settings tab: every option in ~/.config/notchy/config.json, edited live.
 * Changes save on their own (the file is rewritten a moment later) and apply at once.
 * Text fields save when you press Enter or click away; Esc puts the old text back.
 */
IslandPage {
    id: root

    readonly property var o: Config.options
    property string section: "position"
    // A text field is focused: keep the panel open while typing.
    property bool editing: false
    holdOpen: editing

    implicitWidth: 720
    implicitHeight: 258

    readonly property var sections: [
        { id: "position", icon: "open_with", label: "Position" },
        { id: "look", icon: "palette", label: "Look" },
        { id: "behavior", icon: "touch_app", label: "Behavior" },
        { id: "activities", icon: "bolt", label: "Activities" },
        { id: "tabs", icon: "tab", label: "Tabs" },
        { id: "shortcuts", icon: "apps", label: "Shortcuts" },
        { id: "privacy", icon: "shield", label: "Privacy" }
    ]

    function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)); }
    function splitList(text: string): var {
        return text.split(",").map(s => s.trim()).filter(s => s.length > 0);
    }

    RowLayout {
        anchors.fill: parent
        spacing: 16

        // ── Section list ──
        ColumnLayout {
            Layout.preferredWidth: 132
            Layout.fillWidth: false
            Layout.fillHeight: true
            spacing: 1

            Repeater {
                model: root.sections
                delegate: MouseArea {
                    id: chip
                    required property var modelData
                    readonly property bool current: root.section === modelData.id
                    Layout.fillWidth: true
                    implicitHeight: 27
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.section = modelData.id
                    Accessible.role: Accessible.PageTab
                    Accessible.name: modelData.label

                    Rectangle {
                        anchors.fill: parent
                        radius: 9
                        color: chip.current ? IslandStyle.surfaceHigher : chip.containsMouse ? IslandStyle.surface : "transparent"
                        Behavior on color { ColorAnimation { duration: 120 } }
                    }
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        x: 10
                        spacing: 8
                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: chip.modelData.icon
                            iconSize: 16
                            fill: chip.current ? 1 : 0
                            color: chip.current ? IslandStyle.text : IslandStyle.textSecondary
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: chip.modelData.label
                            font.pixelSize: 12
                            font.weight: chip.current ? Font.DemiBold : Font.Normal
                            color: chip.current ? IslandStyle.text : IslandStyle.textSecondary
                        }
                    }
                }
            }
            Item { Layout.fillHeight: true }
            IslandButton {
                Layout.fillWidth: true
                icon: "description"
                label: "config.json"
                iconSize: 15
                size: 28
                radius: 9
                background: IslandStyle.surface
                color: IslandStyle.textSecondary
                tooltip: `Open ${Config.path}`
                onClicked: Quickshell.execDetached(["xdg-open", Config.path])
            }
        }

        Rectangle { Layout.fillHeight: true; implicitWidth: 1; color: IslandStyle.hairline }

        // ── Options ──
        Flickable {
            id: flick
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: content.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            // Each section starts at the top.
            Connections {
                target: root
                function onSectionChanged() { flick.contentY = 0; }
            }

            ColumnLayout {
                id: content
                width: flick.width - 8
                spacing: 6

                // ───── Position ─────
                ColumnLayout {
                    visible: root.section === "position"
                    Layout.fillWidth: true
                    spacing: 6
                    ChoiceRow {
                        label: "Side"
                        hint: "Where the notch sits along the top edge"
                        choices: [{ v: "left", t: "Left" }, { v: "center", t: "Centre" }, { v: "right", t: "Right" }]
                        current: root.o.position.anchor
                        onPicked: v => root.o.position.anchor = v
                    }
                    ToggleRow {
                        label: "Tucked away"
                        hint: "Drag the notch up to tuck it, down to bring it back, sideways to move it"
                        checked: root.o.position.tucked
                        onToggled: v => root.o.position.tucked = v
                    }
                    NumberRow {
                        label: "Gap from top"
                        hint: "Raise it to sit below a bar"
                        value: root.o.position.offsetY; from: 0; to: 200; suffix: "px"
                        onEdited: v => root.o.position.offsetY = v
                    }
                    NumberRow {
                        label: "Gap from side"
                        hint: "Used with Left or Right"
                        enabled: root.o.position.anchor !== "center"
                        value: root.o.position.marginX; from: 0; to: 600; step: 4; suffix: "px"
                        onEdited: v => root.o.position.marginX = v
                    }
                    TextRow {
                        label: "Monitors"
                        hint: `Empty = all. Yours: ${Quickshell.screens.map(s => s.name).join(", ")}`
                        text: (root.o.position.screens ?? []).join(", ")
                        placeholder: "e.g. eDP-1, HDMI-A-1"
                        onCommitted: v => root.o.position.screens = root.splitList(v)
                    }
                }

                // ───── Look ─────
                ColumnLayout {
                    visible: root.section === "look"
                    Layout.fillWidth: true
                    spacing: 6
                    NumberRow {
                        label: "Notch height"
                        value: root.o.appearance.pillHeight; from: 24; to: 56; suffix: "px"
                        onEdited: v => root.o.appearance.pillHeight = v
                    }
                    NumberRow {
                        label: "Idle width"
                        hint: "Closed notch with nothing going on"
                        value: root.o.appearance.idleWidth; from: 60; to: 600; step: 4; suffix: "px"
                        onEdited: v => root.o.appearance.idleWidth = v
                    }
                    NumberRow {
                        label: "Notch corners"
                        hint: "Half the height = a full capsule"
                        value: root.o.appearance.pillRadius; from: 0; to: 28; suffix: "px"
                        onEdited: v => root.o.appearance.pillRadius = v
                    }
                    NumberRow {
                        label: "Panel corners"
                        value: root.o.appearance.expandedRadius; from: 0; to: 48; suffix: "px"
                        onEdited: v => root.o.appearance.expandedRadius = v
                    }
                    TextRow {
                        label: "Notch colour"
                        text: root.o.appearance.background
                        placeholder: "#000000"
                        onCommitted: v => { if (/^#[0-9a-f]{6}$/i.test(v.trim())) root.o.appearance.background = v.trim(); }
                    }
                    ToggleRow {
                        label: "Activity line"
                        hint: "Thin progress strip under the closed notch (song, timer, volume)"
                        checked: root.o.appearance.activityLine
                        onToggled: v => root.o.appearance.activityLine = v
                    }
                    ToggleRow {
                        label: "Glass panel"
                        hint: "The open panel clears to frosted glass"
                        checked: root.o.appearance.glass
                        onToggled: v => root.o.appearance.glass = v
                    }
                    TextRow {
                        label: "Wallpaper"
                        hint: "Shown through the glass. Empty = from swww / hyprpaper, if running"
                        text: root.o.appearance.wallpaperPath
                        placeholder: "~/Pictures/wallpaper.jpg"
                        onCommitted: v => root.o.appearance.wallpaperPath = v.trim()
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        OptionLabel { label: "Accent"; hint: "Highlights and today in the calendar" }
                        Repeater {
                            model: ["#0a84ff", "#30d158", "#ff9f0a", "#ff453a", "#bf5af2", "#64d2ff"]
                            delegate: MouseArea {
                                id: swatch
                                required property string modelData
                                readonly property bool current: root.o.appearance.accent.toLowerCase() === modelData
                                implicitWidth: 20
                                implicitHeight: 20
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.o.appearance.accent = modelData
                                Accessible.role: Accessible.Button
                                Accessible.name: `Accent ${modelData}`
                                Rectangle {
                                    anchors.fill: parent
                                    radius: width / 2
                                    color: swatch.modelData
                                    border.width: swatch.current ? 2 : 0
                                    border.color: "white"
                                }
                            }
                        }
                    }
                    TextRow {
                        label: "Custom accent"
                        text: root.o.appearance.accent
                        placeholder: "#0a84ff"
                        // Only valid hex colours are kept, so a typo can't blank the highlights.
                        onCommitted: v => { if (/^#([0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})$/i.test(v.trim())) root.o.appearance.accent = v.trim(); }
                    }
                    TextRow {
                        label: "Font"
                        hint: "Empty = system font"
                        text: root.o.appearance.fontFamily
                        placeholder: "Inter"
                        onCommitted: v => root.o.appearance.fontFamily = v.trim()
                    }
                    TextRow {
                        label: "Icon font"
                        text: root.o.appearance.iconFont
                        placeholder: "Material Symbols Rounded"
                        onCommitted: v => { if (v.trim().length > 0) root.o.appearance.iconFont = v.trim(); }
                    }
                }

                // ───── Behavior ─────
                ColumnLayout {
                    visible: root.section === "behavior"
                    Layout.fillWidth: true
                    spacing: 6
                    ToggleRow {
                        label: "Open on hover"
                        hint: "Off: click or scroll down to open"
                        checked: root.o.behavior.openOnHover
                        onToggled: v => root.o.behavior.openOnHover = v
                    }
                    NumberRow {
                        label: "Hover delay"
                        enabled: root.o.behavior.openOnHover
                        value: root.o.behavior.hoverOpenDelay; from: 0; to: 1500; step: 20; suffix: "ms"
                        onEdited: v => root.o.behavior.hoverOpenDelay = v
                    }
                    NumberRow {
                        label: "Close delay"
                        hint: "After the pointer leaves"
                        value: root.o.behavior.closeDelay; from: 0; to: 3000; step: 20; suffix: "ms"
                        onEdited: v => root.o.behavior.closeDelay = v
                    }
                    ToggleRow {
                        label: "Gestures"
                        hint: "Scroll down to open, sideways to change track"
                        checked: root.o.behavior.gestures
                        onToggled: v => root.o.behavior.gestures = v
                    }
                    ToggleRow {
                        label: "Hide in fullscreen"
                        hint: "Hyprland only"
                        checked: root.o.behavior.hideInFullscreen
                        onToggled: v => root.o.behavior.hideInFullscreen = v
                    }
                    SubHeading { text: "Focus timer" }
                    NumberRow {
                        label: "Focus"
                        value: Math.round(root.o.timer.focus / 60); from: 1; to: 180; suffix: "min"
                        onEdited: v => { root.o.timer.focus = v * 60; if (!TimerService.pomodoroRunning) TimerService.resetPomodoro(); }
                    }
                    NumberRow {
                        label: "Short break"
                        value: Math.round(root.o.timer.breakTime / 60); from: 1; to: 60; suffix: "min"
                        onEdited: v => root.o.timer.breakTime = v * 60
                    }
                    NumberRow {
                        label: "Long break"
                        value: Math.round(root.o.timer.longBreak / 60); from: 1; to: 120; suffix: "min"
                        onEdited: v => root.o.timer.longBreak = v * 60
                    }
                    NumberRow {
                        label: "Laps before long break"
                        value: root.o.timer.cyclesBeforeLongBreak; from: 1; to: 12
                        onEdited: v => root.o.timer.cyclesBeforeLongBreak = v
                    }
                }

                // ───── Activities ─────
                ColumnLayout {
                    visible: root.section === "activities"
                    Layout.fillWidth: true
                    spacing: 6
                    OptionHint { text: "What the closed notch shows." }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: 16
                        rowSpacing: 6
                        Repeater {
                            model: [
                                { k: "media", t: "Now playing" },
                                { k: "volume", t: "Volume pop-up" },
                                { k: "brightness", t: "Brightness pop-up" },
                                { k: "charging", t: "Charger plugged in" },
                                { k: "battery", t: "Low battery" },
                                { k: "bluetooth", t: "Bluetooth device" },
                                { k: "network", t: "Wi-Fi and VPN" },
                                { k: "downloads", t: "Downloads" },
                                { k: "jobs", t: "notch-run jobs" },
                                { k: "recording", t: "Screen recording" },
                                { k: "calendar", t: "Next event" },
                                { k: "privacyDots", t: "Mic / camera dots" }
                            ]
                            delegate: ToggleRow {
                                required property var modelData
                                Layout.fillWidth: true
                                label: modelData.t
                                checked: root.o.activities[modelData.k]
                                onToggled: v => root.o.activities[modelData.k] = v
                            }
                        }
                    }
                    NumberRow {
                        label: "Low battery at"
                        value: root.o.battery.low; from: 5; to: 50; suffix: "%"
                        onEdited: v => root.o.battery.low = Math.max(v, root.o.battery.critical)
                    }
                    NumberRow {
                        label: "Critical at"
                        value: root.o.battery.critical; from: 1; to: 30; suffix: "%"
                        onEdited: v => root.o.battery.critical = Math.min(v, root.o.battery.low)
                    }
                }

                // ───── Tabs ─────
                ColumnLayout {
                    visible: root.section === "tabs"
                    Layout.fillWidth: true
                    spacing: 4
                    OptionHint { text: "Pick the tabs and their order. The last one can't be hidden." }
                    Repeater {
                        // Shown tabs in order, then the hidden ones.
                        model: Tabs.shown.concat(Tabs.all.filter(t => !Tabs.shownIds.includes(t.id)))
                        delegate: RowLayout {
                            id: tabRow
                            required property var modelData
                            readonly property int pos: Tabs.shownIds.indexOf(modelData.id)
                            readonly property bool on: pos >= 0
                            Layout.fillWidth: true
                            spacing: 8
                            MaterialSymbol {
                                text: tabRow.modelData.icon
                                iconSize: 17
                                fill: tabRow.on ? 1 : 0
                                color: tabRow.on ? IslandStyle.text : IslandStyle.textTertiary
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: tabRow.modelData.label
                                font.pixelSize: 13
                                color: tabRow.on ? IslandStyle.text : IslandStyle.textTertiary
                            }
                            IslandButton {
                                icon: "arrow_upward"; iconSize: 15; size: 26
                                visible: tabRow.on
                                enabled: tabRow.pos > 0
                                tooltip: "Move earlier"
                                onClicked: Tabs.move(tabRow.modelData.id, -1)
                            }
                            IslandButton {
                                icon: "arrow_downward"; iconSize: 15; size: 26
                                visible: tabRow.on
                                enabled: tabRow.pos < Tabs.shownIds.length - 1
                                tooltip: "Move later"
                                onClicked: Tabs.move(tabRow.modelData.id, 1)
                            }
                            Switch {
                                checked: tabRow.on
                                enabled: !(tabRow.on && Tabs.shownIds.length === 1)
                                accessibleName: `Show ${tabRow.modelData.label}`
                                onToggled: Tabs.toggle(tabRow.modelData.id)
                            }
                        }
                    }
                }

                // ───── Shortcuts ─────
                ColumnLayout {
                    id: shortcutsSection
                    visible: root.section === "shortcuts"
                    Layout.fillWidth: true
                    spacing: 6
                    readonly property var links: root.o.links ?? []
                    function setLink(i: int, key: string, value: string): void {
                        const next = links.map(l => Object.assign({}, l));
                        if (!next[i]) return;
                        if (key === "target") {
                            // A link is either a url (scheme:…, no spaces) or a shell command, never both.
                            const isUrl = /^[a-z][a-z0-9+.-]*:\S*$/i.test(value);
                            delete next[i].url;
                            delete next[i].command;
                            if (value.length > 0) next[i][isUrl ? "url" : "command"] = value;
                        } else {
                            next[i][key] = value;
                        }
                        root.o.links = next;
                    }
                    function remove(i: int): void {
                        root.o.links = links.filter((_, j) => j !== i);
                    }
                    OptionHint { text: "Up to four buttons on the Nook tab. A link (https://…) opens in your browser; anything else runs as a shell command. Icons are Material Symbols names, e.g. folder, terminal, mail." }
                    Repeater {
                        model: shortcutsSection.links.length
                        delegate: RowLayout {
                            id: linkRow
                            required property int index
                            readonly property var link: shortcutsSection.links[index] ?? ({})
                            Layout.fillWidth: true
                            spacing: 6
                            MaterialSymbol {
                                text: linkRow.link.icon || "link"
                                iconSize: 18
                                fill: 1
                                color: IslandStyle.text
                            }
                            Field {
                                Layout.preferredWidth: 92
                                text: linkRow.link.name ?? ""
                                placeholder: "Name"
                                onCommitted: v => shortcutsSection.setLink(linkRow.index, "name", v.trim())
                            }
                            Field {
                                Layout.preferredWidth: 92
                                text: linkRow.link.icon ?? ""
                                placeholder: "Icon"
                                onCommitted: v => shortcutsSection.setLink(linkRow.index, "icon", v.trim())
                            }
                            Field {
                                Layout.fillWidth: true
                                text: linkRow.link.url ?? linkRow.link.command ?? ""
                                placeholder: "https://… or a command"
                                onCommitted: v => shortcutsSection.setLink(linkRow.index, "target", v.trim())
                            }
                            IslandButton {
                                icon: "play_arrow"; iconSize: 16; size: 26
                                tooltip: "Try it"
                                onClicked: Shortcuts.launch(linkRow.link)
                            }
                            IslandButton {
                                icon: "delete"; iconSize: 16; size: 26
                                color: IslandStyle.red
                                tooltip: "Remove"
                                onClicked: shortcutsSection.remove(linkRow.index)
                            }
                        }
                    }
                    IslandButton {
                        visible: shortcutsSection.links.length < 4
                        icon: "add"
                        label: "Add shortcut"
                        iconSize: 16
                        size: 28
                        background: IslandStyle.surface
                        onClicked: root.o.links = shortcutsSection.links.concat([{ name: "New", icon: "star", url: "https://example.org" }])
                    }
                }

                // ───── Privacy ─────
                ColumnLayout {
                    visible: root.section === "privacy"
                    Layout.fillWidth: true
                    spacing: 6
                    ToggleRow {
                        label: "Show notifications"
                        hint: "Makes Notchy your notification daemon. Leave off if you run mako, dunst or swaync."
                        checked: root.o.notifications.enabled
                        onToggled: v => root.o.notifications.enabled = v
                    }
                    NumberRow {
                        label: "Notification time"
                        enabled: root.o.notifications.enabled
                        value: Math.round(root.o.notifications.timeout / 1000); from: 2; to: 60; suffix: "s"
                        onEdited: v => root.o.notifications.timeout = v * 1000
                    }
                    ToggleRow {
                        label: "Notifications over fullscreen"
                        hint: "Critical ones always show"
                        enabled: root.o.notifications.enabled
                        checked: root.o.notifications.showOverFullscreen
                        onToggled: v => root.o.notifications.showOverFullscreen = v
                    }
                    ToggleRow {
                        label: "Lyrics in the notch"
                        hint: "Sends the playing song's title, artist, album and length to lrclib.net"
                        checked: root.o.media.lyricsInPill
                        onToggled: v => root.o.media.lyricsInPill = v
                    }
                    ToggleRow {
                        label: "Send to phone"
                        hint: "Drop files on the Tray's phone zone (KDE Connect)"
                        checked: root.o.phone.enabled
                        onToggled: v => root.o.phone.enabled = v
                    }
                    TextRow {
                        label: "Ignored networks"
                        hint: "Device name prefixes never shown as Wi-Fi or VPN changes"
                        text: (root.o.network.ignoreInterfaces ?? []).join(", ")
                        placeholder: "tailscale, zt"
                        onCommitted: v => root.o.network.ignoreInterfaces = root.splitList(v)
                    }
                    OptionHint { text: `Everything stays on this computer: settings in ${Paths.config}; notes, to-dos, events and the tray in ${Paths.state}.` }
                }
            }
        }
    }

    // ───────────── Building blocks ─────────────
    component OptionLabel: ColumnLayout {
        id: ol
        property string label
        property string hint: ""
        Layout.fillWidth: true
        Layout.preferredWidth: 120 // a long wrapping hint must not push the controls out
        spacing: 0
        StyledText {
            Layout.fillWidth: true
            text: ol.label
            font.pixelSize: 13
            color: IslandStyle.text
            elide: Text.ElideRight
        }
        StyledText {
            Layout.fillWidth: true
            visible: ol.hint.length > 0
            text: ol.hint
            font.pixelSize: 11
            color: IslandStyle.textTertiary
            wrapMode: Text.WordWrap
        }
    }
    component OptionHint: StyledText {
        Layout.fillWidth: true
        font.pixelSize: 11
        color: IslandStyle.textTertiary
        wrapMode: Text.WordWrap
    }
    component SubHeading: StyledText {
        Layout.topMargin: 6
        font.pixelSize: 12
        font.weight: Font.DemiBold
        color: IslandStyle.textSecondary
    }

    component Switch: MouseArea {
        id: sw
        property bool checked: false
        property string accessibleName: ""
        signal toggled()
        implicitWidth: 36
        implicitHeight: 22
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        opacity: enabled ? 1 : 0.4
        onClicked: sw.toggled()
        Accessible.role: Accessible.CheckBox
        Accessible.name: accessibleName
        Accessible.checked: checked
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: sw.checked ? IslandStyle.green : IslandStyle.surfaceHigher
            Behavior on color { ColorAnimation { duration: 140 } }
            Rectangle {
                width: parent.height - 4
                height: width
                radius: width / 2
                y: 2
                x: sw.checked ? parent.width - width - 2 : 2
                color: "white"
                Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            }
        }
    }

    component ToggleRow: RowLayout {
        id: tr
        property string label
        property string hint: ""
        property bool checked
        signal toggled(bool value)
        Layout.fillWidth: true
        spacing: 10
        opacity: enabled ? 1 : 0.45
        OptionLabel { label: tr.label; hint: tr.hint }
        Switch {
            checked: tr.checked
            accessibleName: tr.label
            onToggled: tr.toggled(!tr.checked)
        }
    }

    component NumberRow: RowLayout {
        id: nr
        property string label
        property string hint: ""
        property int value
        property int from: 0
        property int to: 100
        property int step: 1
        property string suffix: ""
        signal edited(int value)
        function nudge(n) {
            const next = root.clamp(nr.value + n * nr.step, nr.from, nr.to);
            if (next !== nr.value) nr.edited(next);
        }
        Layout.fillWidth: true
        spacing: 6
        opacity: enabled ? 1 : 0.45
        OptionLabel { label: nr.label; hint: nr.hint }
        IslandButton { icon: "remove"; iconSize: 15; size: 26; background: IslandStyle.surface; enabled: nr.enabled && nr.value > nr.from; tooltip: "Less"; onClicked: nr.nudge(-1) }
        Rectangle {
            implicitWidth: 66
            implicitHeight: 26
            radius: 8
            color: IslandStyle.surface
            StyledText {
                anchors.centerIn: parent
                text: nr.suffix.length > 0 ? `${nr.value} ${nr.suffix}` : `${nr.value}`
                font.pixelSize: 12
                font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
            }
            WheelHandler {
                enabled: nr.enabled
                onWheel: event => nr.nudge(event.angleDelta.y > 0 ? 1 : -1)
            }
        }
        IslandButton { icon: "add"; iconSize: 15; size: 26; background: IslandStyle.surface; enabled: nr.enabled && nr.value < nr.to; tooltip: "More"; onClicked: nr.nudge(1) }
    }

    component ChoiceRow: RowLayout {
        id: cr
        property string label
        property string hint: ""
        property var choices: []
        property string current
        signal picked(string value)
        Layout.fillWidth: true
        spacing: 10
        OptionLabel { label: cr.label; hint: cr.hint }
        Rectangle {
            implicitWidth: choiceRow.implicitWidth + 4
            implicitHeight: 28
            radius: 9
            color: IslandStyle.surface
            Row {
                id: choiceRow
                anchors.centerIn: parent
                spacing: 2
                Repeater {
                    model: cr.choices
                    delegate: MouseArea {
                        id: choice
                        required property var modelData
                        readonly property bool on: cr.current === modelData.v
                        implicitWidth: choiceText.implicitWidth + 20
                        implicitHeight: 24
                        cursorShape: Qt.PointingHandCursor
                        onClicked: cr.picked(modelData.v)
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: modelData.t
                        Accessible.checked: on
                        Rectangle {
                            anchors.fill: parent
                            radius: 7
                            color: choice.on ? IslandStyle.surfaceHigher : "transparent"
                        }
                        StyledText {
                            id: choiceText
                            anchors.centerIn: parent
                            text: choice.modelData.t
                            font.pixelSize: 12
                            font.weight: choice.on ? Font.DemiBold : Font.Normal
                            color: choice.on ? IslandStyle.text : IslandStyle.textSecondary
                        }
                    }
                }
            }
        }
    }

    // A one-line text box. Saves on Enter or when it loses focus; Esc puts the old text back.
    component Field: Rectangle {
        id: field
        property string text
        property string placeholder: ""
        signal committed(string value)
        implicitHeight: 28
        implicitWidth: 200
        radius: 8
        color: IslandStyle.surface
        border.width: input.activeFocus ? 1 : 0
        border.color: IslandStyle.blue
        // Re-sync when the config changes underneath (another field, or the file edited by hand).
        onTextChanged: if (!input.activeFocus) input.text = text
        TextInput {
            id: input
            anchors.fill: parent
            anchors.leftMargin: 9
            anchors.rightMargin: 9
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            text: field.text
            color: IslandStyle.text
            selectionColor: IslandStyle.blue
            selectedTextColor: "white"
            selectByMouse: true
            font.family: Config.options.appearance.fontFamily || Qt.application.font.family
            font.pixelSize: 12
            Accessible.role: Accessible.EditableText
            Accessible.name: field.placeholder
            onActiveFocusChanged: {
                root.editing = activeFocus;
                if (!activeFocus && text !== field.text) field.committed(text);
            }
            Keys.onReturnPressed: { field.committed(text); focus = false; }
            Keys.onEnterPressed: { field.committed(text); focus = false; }
            Keys.onEscapePressed: { text = field.text; focus = false; }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                visible: input.text.length === 0 && !input.activeFocus
                text: field.placeholder
                font.pixelSize: 12
                color: IslandStyle.textTertiary
            }
        }
    }

    component TextRow: RowLayout {
        id: txr
        property string label
        property string hint: ""
        property string text
        property string placeholder: ""
        signal committed(string value)
        Layout.fillWidth: true
        spacing: 10
        OptionLabel { label: txr.label; hint: txr.hint; Layout.preferredWidth: 200; Layout.fillWidth: false }
        Field {
            Layout.fillWidth: true
            text: txr.text
            placeholder: txr.placeholder
            onCommitted: v => txr.committed(v)
        }
    }
}
