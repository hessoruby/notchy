import QtQuick
import QtQuick.Layouts

// Settings tab: every option this build uses, edited live and saved to config.json.
Item {
    id: root
    readonly property var o: config.options
    property string section: "position"
    readonly property bool typing: false
    implicitWidth: 700
    implicitHeight: 258

    readonly property var sections: [
        { id: "position", icon: "open_with", label: "Position" },
        { id: "look", icon: "palette", label: "Look" },
        { id: "behavior", icon: "touch_app", label: "Behavior" },
        { id: "activities", icon: "bolt", label: "Activities" },
        { id: "tabs", icon: "tab", label: "Tabs" },
        { id: "shortcuts", icon: "apps", label: "Shortcuts" },
        { id: "system", icon: "settings", label: "System" }
    ]
    function splitList(text) { return text.split(",").map(s => s.trim()).filter(s => s.length > 0); }

    RowLayout {
        anchors.fill: parent
        spacing: 16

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
                        color: chip.current ? Style.surfaceHigher : chip.containsMouse ? Style.surface : "transparent"
                    }
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        x: 10
                        spacing: 8
                        Icon { anchors.verticalCenter: parent.verticalCenter; text: chip.modelData.icon; size: 16; fill: chip.current ? 1 : 0; color: chip.current ? Style.text : Style.textSecondary }
                        Label { anchors.verticalCenter: parent.verticalCenter; text: chip.modelData.label; font.pixelSize: 12; font.weight: chip.current ? Font.DemiBold : Font.Normal; color: chip.current ? Style.text : Style.textSecondary }
                    }
                }
            }
            Item { Layout.fillHeight: true }
        }

        Rectangle { Layout.fillHeight: true; implicitWidth: 1; color: Style.hairline }

        Flickable {
            id: flick
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: content.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            Connections { target: root; function onSectionChanged() { flick.contentY = 0; } }

            ColumnLayout {
                id: content
                width: flick.width - 8
                spacing: 6

                // Position
                ColumnLayout {
                    visible: root.section === "position"
                    Layout.fillWidth: true
                    spacing: 6
                    ChoiceRow {
                        label: "Side"; hint: "Where the notch sits along the top edge"
                        choices: [{ v: "left", t: "Left" }, { v: "center", t: "Centre" }, { v: "right", t: "Right" }]
                        current: root.o.position.anchor
                        onPicked: v => config.set("position.anchor", v)
                    }
                    ToggleRow { label: "Tucked away"; hint: "Drag the notch up to tuck it, down to bring it back, sideways to move it"; checked: root.o.position.tucked; onToggled: v => config.set("position.tucked", v) }
                    NumberRow { label: "Gap from top"; value: root.o.position.offsetY; from: 0; to: 200; suffix: "px"; onEdited: v => config.set("position.offsetY", v) }
                    NumberRow {
                        label: "Gap from side"; hint: "Used with Left or Right"
                        enabled: root.o.position.anchor !== "center"
                        value: root.o.position.marginX; from: 0; to: 600; step: 4; suffix: "px"
                        onEdited: v => config.set("position.marginX", v)
                    }
                    TextRow {
                        label: "Monitors"
                        hint: `Empty = every monitor. This one: ${screenName}`
                        text: root.o.position.screens.join(", ")
                        placeholder: "every monitor"
                        onCommitted: v => config.set("position.screens", root.splitList(v))
                    }
                }

                // Look
                ColumnLayout {
                    visible: root.section === "look"
                    Layout.fillWidth: true
                    spacing: 6
                    NumberRow { label: "Notch height"; value: root.o.appearance.pillHeight; from: 24; to: 56; suffix: "px"; onEdited: v => config.set("appearance.pillHeight", v) }
                    NumberRow { label: "Idle width"; value: root.o.appearance.idleWidth; from: 60; to: 600; step: 4; suffix: "px"; onEdited: v => config.set("appearance.idleWidth", v) }
                    NumberRow { label: "Notch corners"; hint: "Half the height = a full capsule"; value: root.o.appearance.pillRadius; from: 0; to: 28; suffix: "px"; onEdited: v => config.set("appearance.pillRadius", v) }
                    TextRow { label: "Notch colour"; text: root.o.appearance.background; placeholder: "#000000"; onCommitted: v => { if (/^#[0-9a-f]{6}$/i.test(v.trim())) config.set("appearance.background", v.trim()); } }
                    NumberRow { label: "Panel corners"; value: root.o.appearance.expandedRadius; from: 0; to: 48; suffix: "px"; onEdited: v => config.set("appearance.expandedRadius", v) }
                    ToggleRow { label: "Activity line"; hint: "Thin progress strip under the closed notch"; checked: root.o.appearance.activityLine; onToggled: v => config.set("appearance.activityLine", v) }
                    ToggleRow { label: "Glass panel"; hint: "Your wallpaper glows through the open panel"; checked: root.o.appearance.glass; onToggled: v => config.set("appearance.glass", v) }
                    TextRow {
                        label: "Wallpaper"; hint: launcher.isWindows ? "Empty = your Windows wallpaper" : "Image shown through the glass"
                        text: root.o.appearance.wallpaperPath
                        placeholder: launcher.isWindows ? "C:\\Users\\you\\Pictures\\wall.jpg" : "~/Pictures/wall.jpg"
                        onCommitted: v => config.set("appearance.wallpaperPath", v.trim())
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        OptionLabel { label: "Accent" }
                        Repeater {
                            model: ["#0a84ff", "#30d158", "#ff9f0a", "#ff453a", "#bf5af2", "#64d2ff"]
                            delegate: MouseArea {
                                id: swatch
                                required property string modelData
                                implicitWidth: 20; implicitHeight: 20
                                cursorShape: Qt.PointingHandCursor
                                onClicked: config.set("appearance.accent", modelData)
                                Accessible.role: Accessible.Button
                                Accessible.name: `Accent ${modelData}`
                                Rectangle {
                                    anchors.fill: parent
                                    radius: 10
                                    color: swatch.modelData
                                    border.width: root.o.appearance.accent.toLowerCase() === swatch.modelData ? 2 : 0
                                    border.color: "white"
                                }
                            }
                        }
                    }
                    TextRow {
                        label: "Custom accent"; text: root.o.appearance.accent; placeholder: "#0a84ff"
                        onCommitted: v => { if (/^#([0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})$/i.test(v.trim())) config.set("appearance.accent", v.trim()); }
                    }
                    TextRow { label: "Font"; hint: "Empty = system font"; text: root.o.appearance.fontFamily; placeholder: "Segoe UI Variable"; onCommitted: v => config.set("appearance.fontFamily", v.trim()) }
                }

                // Behavior
                ColumnLayout {
                    visible: root.section === "behavior"
                    Layout.fillWidth: true
                    spacing: 6
                    ToggleRow { label: "Open on hover"; hint: "Off: click to open"; checked: root.o.behavior.openOnHover; onToggled: v => config.set("behavior.openOnHover", v) }
                    NumberRow { label: "Hover delay"; enabled: root.o.behavior.openOnHover; value: root.o.behavior.hoverOpenDelay; from: 0; to: 1500; step: 20; suffix: "ms"; onEdited: v => config.set("behavior.hoverOpenDelay", v) }
                    NumberRow { label: "Close delay"; value: root.o.behavior.closeDelay; from: 0; to: 3000; step: 20; suffix: "ms"; onEdited: v => config.set("behavior.closeDelay", v) }
                    ToggleRow { label: "Gestures"; hint: "Scroll down to open, sideways to change track"; checked: root.o.behavior.gestures; onToggled: v => config.set("behavior.gestures", v) }
                    SubHeading { text: "Focus timer" }
                    NumberRow { label: "Focus"; value: Math.round(root.o.timer.focus / 60); from: 1; to: 180; suffix: "min"; onEdited: v => config.set("timer.focus", v * 60) }
                    NumberRow { label: "Short break"; value: Math.round(root.o.timer.breakTime / 60); from: 1; to: 60; suffix: "min"; onEdited: v => config.set("timer.breakTime", v * 60) }
                    NumberRow { label: "Long break"; value: Math.round(root.o.timer.longBreak / 60); from: 1; to: 120; suffix: "min"; onEdited: v => config.set("timer.longBreak", v * 60) }
                    NumberRow { label: "Laps before long break"; value: root.o.timer.cyclesBeforeLongBreak; from: 1; to: 12; onEdited: v => config.set("timer.cyclesBeforeLongBreak", v) }
                }

                // Activities
                ColumnLayout {
                    visible: root.section === "activities"
                    Layout.fillWidth: true
                    spacing: 6
                    OptionHint { text: "What the closed notch shows." }
                    Repeater {
                        model: [
                            { k: "media", t: "Now playing" },
                            { k: "volume", t: "Volume pop-up" },
                            { k: "charging", t: "Charger plugged in" },
                            { k: "battery", t: "Low battery" }
                        ]
                        delegate: ToggleRow {
                            required property var modelData
                            label: modelData.t
                            checked: root.o.activities[modelData.k]
                            onToggled: v => config.set("activities." + modelData.k, v)
                        }
                    }
                    NumberRow { label: "Low battery at"; value: root.o.battery.low; from: 5; to: 50; suffix: "%"; onEdited: v => config.set("battery.low", Math.max(v, root.o.battery.critical)) }
                    NumberRow { label: "Critical at"; value: root.o.battery.critical; from: 1; to: 30; suffix: "%"; onEdited: v => config.set("battery.critical", Math.min(v, root.o.battery.low)) }
                }

                // Tabs
                ColumnLayout {
                    visible: root.section === "tabs"
                    Layout.fillWidth: true
                    spacing: 4
                    OptionHint { text: "Pick the tabs and their order. The last one can't be hidden." }
                    Repeater {
                        model: tabs.shown.concat(tabs.all.filter(t => !tabs.shownIds.includes(t.id)))
                        delegate: RowLayout {
                            id: tabRow
                            required property var modelData
                            readonly property int pos: tabs.shownIds.indexOf(modelData.id)
                            readonly property bool on: pos >= 0
                            Layout.fillWidth: true
                            spacing: 8
                            Icon { text: tabRow.modelData.icon; size: 17; fill: tabRow.on ? 1 : 0; color: tabRow.on ? Style.text : Style.textTertiary }
                            Label { Layout.fillWidth: true; text: tabRow.modelData.label; color: tabRow.on ? Style.text : Style.textTertiary }
                            Btn { icon: "arrow_upward"; iconSize: 15; size: 26; visible: tabRow.on; enabled: tabRow.pos > 0; tooltip: "Move earlier"; onClicked: tabs.move(tabRow.modelData.id, -1) }
                            Btn { icon: "arrow_downward"; iconSize: 15; size: 26; visible: tabRow.on; enabled: tabRow.pos < tabs.shownIds.length - 1; tooltip: "Move later"; onClicked: tabs.move(tabRow.modelData.id, 1) }
                            Toggle {
                                checked: tabRow.on
                                enabled: !(tabRow.on && tabs.shownIds.length === 1)
                                accessibleName: `Show ${tabRow.modelData.label}`
                                onToggled: tabs.toggle(tabRow.modelData.id)
                            }
                        }
                    }
                }

                // Shortcuts
                ColumnLayout {
                    id: sc
                    visible: root.section === "shortcuts"
                    Layout.fillWidth: true
                    spacing: 6
                    readonly property var links: root.o.links
                    function setLink(i, key, value) {
                        const next = links.map(l => Object.assign({}, l));
                        if (!next[i]) return;
                        if (key === "target") {
                            const isUrl = /^[a-z][a-z0-9+.-]*:\S*$/i.test(value) && !/^[a-z]:\\/i.test(value);
                            delete next[i].url;
                            delete next[i].command;
                            if (value.length > 0) next[i][isUrl ? "url" : "command"] = value;
                        } else {
                            next[i][key] = value;
                        }
                        config.set("links", next);
                    }
                    OptionHint { text: "Up to four buttons on the Nook tab. A link (https://…) opens in your browser; anything else runs as a command. Icons are Material Symbols names: folder, terminal, mail…" }
                    Repeater {
                        model: sc.links.length
                        delegate: RowLayout {
                            id: linkRow
                            required property int index
                            readonly property var link: sc.links[index] ?? ({})
                            Layout.fillWidth: true
                            spacing: 6
                            Icon { text: linkRow.link.icon || "link"; size: 18; fill: 1 }
                            Field { Layout.preferredWidth: 90; text: linkRow.link.name ?? ""; placeholder: "Name"; onCommitted: v => sc.setLink(linkRow.index, "name", v.trim()) }
                            Field { Layout.preferredWidth: 90; text: linkRow.link.icon ?? ""; placeholder: "Icon"; onCommitted: v => sc.setLink(linkRow.index, "icon", v.trim()) }
                            Field { Layout.fillWidth: true; text: linkRow.link.url ?? linkRow.link.command ?? ""; placeholder: "https://… or a command"; onCommitted: v => sc.setLink(linkRow.index, "target", v.trim()) }
                            Btn { icon: "play_arrow"; iconSize: 16; size: 26; tooltip: "Try it"; onClicked: launcher.launch(linkRow.link) }
                            Btn { icon: "delete"; iconSize: 16; size: 26; color: Style.red; tooltip: "Remove"; onClicked: config.set("links", sc.links.filter((_, j) => j !== linkRow.index)) }
                        }
                    }
                    Btn {
                        visible: sc.links.length < 4
                        icon: "add"; label: "Add shortcut"; iconSize: 16; size: 28
                        background: Style.surface
                        onClicked: config.set("links", sc.links.concat([{ name: "New", icon: "star", url: "https://example.org" }]))
                    }
                }

                // System
                ColumnLayout {
                    visible: root.section === "system"
                    Layout.fillWidth: true
                    spacing: 6
                    ToggleRow {
                        label: launcher.isWindows ? "Start with Windows" : "Start when you log in"
                        checked: launcher.autostart
                        onToggled: v => launcher.autostart = v
                    }
                    RowLayout {
                        spacing: 8
                        Btn { icon: "description"; label: "Open config.json"; iconSize: 15; size: 28; background: Style.surface; onClicked: launcher.openPath(config.path) }
                        Btn { icon: "folder"; label: "Open data folder"; iconSize: 15; size: 28; background: Style.surface; onClicked: launcher.openPath(config.dataPath) }
                    }
                    OptionHint { text: `Everything stays on this computer: settings in ${config.path}; notes and to-dos in ${config.dataPath}. Notchy sends nothing anywhere.` }
                }
            }
        }
    }

    // ── Building blocks ──
    component OptionLabel: ColumnLayout {
        id: ol
        property string label
        property string hint: ""
        Layout.fillWidth: true
        Layout.preferredWidth: 120 // a long wrapping hint must not push the controls out
        spacing: 0
        Label { Layout.fillWidth: true; text: ol.label; elide: Text.ElideRight }
        Label { Layout.fillWidth: true; visible: ol.hint.length > 0; text: ol.hint; font.pixelSize: 11; color: Style.textTertiary; wrapMode: Text.WordWrap }
    }
    component OptionHint: Label { Layout.fillWidth: true; font.pixelSize: 11; color: Style.textTertiary; wrapMode: Text.WordWrap }
    component SubHeading: Label { Layout.topMargin: 6; font.pixelSize: 12; font.weight: Font.DemiBold; color: Style.textSecondary }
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
        Toggle { checked: tr.checked; accessibleName: tr.label; onToggled: tr.toggled(!tr.checked) }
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
            const next = Math.max(nr.from, Math.min(nr.to, nr.value + n * nr.step));
            if (next !== nr.value) nr.edited(next);
        }
        Layout.fillWidth: true
        spacing: 6
        opacity: enabled ? 1 : 0.45
        OptionLabel { label: nr.label; hint: nr.hint }
        Btn { icon: "remove"; iconSize: 15; size: 26; background: Style.surface; enabled: nr.enabled && nr.value > nr.from; tooltip: "Less"; onClicked: nr.nudge(-1) }
        Rectangle {
            implicitWidth: 66; implicitHeight: 26; radius: 8
            color: Style.surface
            Label { anchors.centerIn: parent; text: nr.suffix.length > 0 ? `${nr.value} ${nr.suffix}` : `${nr.value}`; font.pixelSize: 12; font.weight: Font.DemiBold }
            WheelHandler { enabled: nr.enabled; onWheel: event => nr.nudge(event.angleDelta.y > 0 ? 1 : -1) }
        }
        Btn { icon: "add"; iconSize: 15; size: 26; background: Style.surface; enabled: nr.enabled && nr.value < nr.to; tooltip: "More"; onClicked: nr.nudge(1) }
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
            implicitWidth: choiceRow.implicitWidth + 4; implicitHeight: 28; radius: 9
            color: Style.surface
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
                        implicitWidth: choiceText.implicitWidth + 20; implicitHeight: 24
                        cursorShape: Qt.PointingHandCursor
                        onClicked: cr.picked(modelData.v)
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: modelData.t
                        Accessible.checked: on
                        Rectangle { anchors.fill: parent; radius: 7; color: choice.on ? Style.surfaceHigher : "transparent" }
                        Label { id: choiceText; anchors.centerIn: parent; text: choice.modelData.t; font.pixelSize: 12; font.weight: choice.on ? Font.DemiBold : Font.Normal; color: choice.on ? Style.text : Style.textSecondary }
                    }
                }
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
        OptionLabel { label: txr.label; hint: txr.hint; Layout.preferredWidth: 190; Layout.fillWidth: false }
        Field { Layout.fillWidth: true; text: txr.text; placeholder: txr.placeholder; onCommitted: v => txr.committed(v) }
    }
}
