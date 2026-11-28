import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C

// Home tab: now playing, focus timer, your shortcuts, system stats, and today.
Item {
    id: root
    signal openTab(string tab)
    implicitWidth: row.implicitWidth
    implicitHeight: 120

    function fmt(seconds) {
        const s = Math.max(0, Math.floor(seconds || 0));
        return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`;
    }
    component Divider: Rectangle {
        Layout.fillHeight: true
        Layout.topMargin: 4
        Layout.bottomMargin: 4
        implicitWidth: 1
        color: Qt.rgba(1, 1, 1, 0.1)
    }

    RowLayout {
        id: row
        anchors.fill: parent
        spacing: 18

        // ── Now playing ──
        RowLayout {
            visible: config.options.activities.media
            Layout.preferredWidth: 262
            Layout.fillHeight: true
            spacing: 14
            Rectangle {
                Layout.preferredWidth: 96
                Layout.preferredHeight: 96
                radius: 14
                color: Style.surfaceHigh
                clip: true
                Image {
                    anchors.fill: parent
                    source: media.art
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: Qt.size(192, 192)
                    asynchronous: true
                    visible: status === Image.Ready
                }
                Icon {
                    anchors.centerIn: parent
                    visible: media.art.length === 0
                    text: "music_note"
                    size: 34
                    color: Style.textTertiary
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 2
                Label {
                    Layout.fillWidth: true
                    text: media.title.length > 0 ? media.title : "Nothing playing"
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Label {
                    Layout.fillWidth: true
                    text: media.title.length > 0 ? media.artist : "Play something to see it here"
                    color: Style.textSecondary
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }
                RowLayout {
                    Layout.topMargin: 6
                    spacing: 4
                    Btn { icon: "fast_rewind"; iconSize: 20; enabled: media.title.length > 0; tooltip: "Previous"; onClicked: media.previous() }
                    Btn {
                        icon: media.playing ? "pause" : "play_arrow"
                        iconSize: 26; size: 36
                        enabled: media.title.length > 0
                        tooltip: media.playing ? "Pause" : "Play"
                        onClicked: media.toggle()
                    }
                    Btn { icon: "fast_forward"; iconSize: 20; enabled: media.title.length > 0; tooltip: "Next"; onClicked: media.next() }
                }
                RowLayout {
                    visible: media.length > 0
                    spacing: 8
                    Label { text: root.fmt(media.position); font.pixelSize: 10; color: Style.textTertiary }
                    Rectangle {
                        Layout.preferredWidth: 56
                        implicitHeight: 4
                        radius: 2
                        color: Qt.rgba(1, 1, 1, 0.16)
                        Rectangle {
                            height: parent.height
                            radius: 2
                            width: parent.width * Math.min(1, media.position / Math.max(1, media.length))
                            color: Style.text
                        }
                    }
                    Label { text: "-" + root.fmt(media.length - media.position); font.pixelSize: 10; color: Style.textTertiary }
                }
            }
        }

        Divider { visible: config.options.activities.media }

        // ── Focus timer ──
        ColumnLayout {
            Layout.preferredWidth: 170
            Layout.fillHeight: true
            spacing: 6
            RowLayout {
                Label {
                    text: focusTimer.onBreak ? "Break" : "Focus"
                    color: focusTimer.onBreak ? Style.green : Style.orange
                    font.weight: Font.DemiBold
                }
                Item { Layout.fillWidth: true }
                Label {
                    text: root.fmt(focusTimer.secondsLeft)
                    color: focusTimer.onBreak ? Style.green : Style.orange
                    font.pixelSize: 30
                    font.weight: Font.Medium
                    font.features: { "tnum": 1 }
                }
            }
            // Length of a focus lap: scroll or use − / + while stopped.
            RowLayout {
                spacing: 4
                opacity: focusTimer.running ? 0.45 : 1
                Btn {
                    icon: "remove"; iconSize: 15; size: 26
                    enabled: !focusTimer.running && config.options.timer.focus > 300
                    tooltip: "5 minutes shorter"
                    onClicked: config.set("timer.focus", config.options.timer.focus - 300)
                }
                Label {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: `${Math.round(config.options.timer.focus / 60)} min focus`
                    color: Style.textSecondary
                    font.pixelSize: 12
                }
                Btn {
                    icon: "add"; iconSize: 15; size: 26
                    enabled: !focusTimer.running && config.options.timer.focus < 3 * 3600
                    tooltip: "5 minutes longer"
                    onClicked: config.set("timer.focus", config.options.timer.focus + 300)
                }
            }
            RowLayout {
                spacing: 6
                Btn {
                    icon: focusTimer.running ? "pause" : "play_arrow"
                    label: focusTimer.running ? "Pause" : (focusTimer.secondsLeft < focusTimer.lapLength ? "Resume" : "Start")
                    iconSize: 16; size: 30
                    color: Style.orange
                    background: Style.orangeSoft
                    hoverBackground: Qt.rgba(1, 0.62, 0.04, 0.28)
                    onClicked: focusTimer.toggle()
                }
                Btn {
                    icon: "restart_alt"; iconSize: 17
                    color: Style.orange
                    background: Style.orangeSoft
                    hoverBackground: Qt.rgba(1, 0.62, 0.04, 0.28)
                    tooltip: "Reset timer"
                    onClicked: focusTimer.reset()
                }
            }
        }

        Divider { visible: shortcuts.visible }

        // ── Shortcuts (`links`: up to four) ──
        GridLayout {
            id: shortcuts
            readonly property var links: config.options.links
            visible: links.length > 0
            Layout.alignment: Qt.AlignVCenter
            columns: 2
            rowSpacing: 8
            columnSpacing: 8
            Repeater {
                model: shortcuts.links
                delegate: MouseArea {
                    id: link
                    required property var modelData
                    implicitWidth: 44
                    implicitHeight: 44
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: launcher.launch(modelData)
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData.name || modelData.url || modelData.command
                    Rectangle {
                        anchors.fill: parent
                        radius: 12
                        color: link.pressed ? Style.surfaceHigher : link.containsMouse ? Style.surfaceHigh : Style.surface
                        border.width: 1
                        border.color: Style.hairline
                    }
                    Icon {
                        anchors.centerIn: parent
                        text: link.modelData.icon || (link.modelData.url ? "link" : "terminal")
                        size: 20
                        fill: 1
                    }
                    C.ToolTip {
                        visible: link.containsMouse
                        delay: 500
                        text: link.Accessible.name
                        contentItem: Label { text: link.Accessible.name; font.pixelSize: 12 }
                        background: Rectangle { color: Style.surfaceSolid; radius: 7; border.width: 1; border.color: Style.hairline }
                    }
                }
            }
        }

        Divider {}

        // ── System: one row each, label + value + slim meter ──
        ColumnLayout {
            Layout.preferredWidth: 150
            Layout.fillWidth: false
            Layout.alignment: Qt.AlignVCenter
            spacing: 12
            StatRow { symbol: "memory"; label: "CPU"; level: system.cpu; accent: system.cpu > 0.85 ? Style.red : Style.green }
            StatRow { symbol: "memory_alt"; label: "Memory"; level: system.memory; accent: system.memory > 0.9 ? Style.red : Style.accent }
            StatRow {
                visible: system.batteryAvailable
                symbol: system.charging ? "battery_charging_full" : "battery_full"
                label: system.charging ? "Charging" : "Battery"
                level: system.batteryPercent
                accent: system.charging ? Style.green : system.batteryPercent * 100 <= config.options.battery.low ? Style.red : Style.yellow
            }
        }

        Divider {}

        // ── Today ──
        MouseArea {
            id: today
            Layout.preferredWidth: 170
            Layout.fillHeight: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.openTab("notes")
            Accessible.role: Accessible.Button
            Accessible.name: "Open notes"
            readonly property var pending: notes.todos.filter(t => !t.done)
            property date now: new Date()
            Timer { interval: 60000; running: true; repeat: true; onTriggered: today.now = new Date() }
            ColumnLayout {
                anchors.fill: parent
                spacing: 4
                Label {
                    text: Qt.locale().toString(today.now, "dddd")
                    color: Style.accent
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                }
                Label {
                    text: Qt.locale().toString(today.now, "d MMMM")
                    font.pixelSize: 20
                    font.weight: Font.Bold
                }
                Item { Layout.fillHeight: true }
                Label {
                    Layout.fillWidth: true
                    text: today.pending.length > 0 ? "○  " + today.pending[0].content : "Nothing to do"
                    color: Style.textSecondary
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }
                Label {
                    visible: today.pending.length > 1
                    text: `+${today.pending.length - 1} more`
                    color: Style.textTertiary
                    font.pixelSize: 11
                }
            }
        }
    }

    component StatRow: ColumnLayout {
        id: stat
        property string symbol
        property string label
        property real level: 0
        property color accent
        Layout.fillWidth: true
        spacing: 5
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Icon { text: stat.symbol; size: 14; fill: 1; color: Style.textSecondary }
            Label { Layout.fillWidth: true; text: stat.label; color: Style.textSecondary; font.pixelSize: 12 }
            Label { text: `${Math.round(Math.max(0, Math.min(1, stat.level)) * 100)}%`; font.pixelSize: 12; font.weight: Font.DemiBold; font.features: { "tnum": 1 } }
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 4
            radius: 2
            color: Qt.rgba(1, 1, 1, 0.1)
            Rectangle {
                height: parent.height
                radius: 2
                width: parent.width * Math.max(0, Math.min(1, stat.level))
                color: stat.accent
                Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
            }
        }
    }
}
