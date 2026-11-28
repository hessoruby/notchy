pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.common
import qs.common.widgets

/** Home tab: now playing, focus timer, your shortcuts, system stats, and the week strip. */
IslandPage {
    id: root
    signal openTab(string tab)

    readonly property var player: MprisController.activePlayer
    readonly property bool hasPlayer: (player?.trackTitle ?? "").length > 0

    implicitWidth: row.implicitWidth
    implicitHeight: 120

    Timer {
        running: root.active && (root.player?.isPlaying ?? false)
        interval: 1000
        repeat: true
        triggeredOnStart: true
        onTriggered: root.player.positionChanged()
    }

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

    component Label: StyledText {
        color: IslandStyle.text
        font.pixelSize: 13
    }

    RowLayout {
        id: row
        anchors.fill: parent
        spacing: 18

        // ── Now playing ──
        RowLayout {
            Layout.preferredWidth: 262
            Layout.fillHeight: true
            spacing: 14

            MouseArea {
                Layout.preferredWidth: 96
                Layout.preferredHeight: 96
                cursorShape: Qt.PointingHandCursor
                onClicked: root.openTab("music")
                Accessible.role: Accessible.Button
                Accessible.name: "Open music"

                ClippingRectangle {
                    anchors.fill: parent
                    radius: 14
                    color: IslandStyle.surfaceHigh
                    Image {
                        anchors.fill: parent
                        source: root.player?.trackArtUrl ?? ""
                        fillMode: Image.PreserveAspectCrop
                        sourceSize: Qt.size(192, 192)
                        asynchronous: true
                    }
                    MaterialSymbol {
                        anchors.centerIn: parent
                        visible: !root.hasPlayer || (root.player?.trackArtUrl ?? "") === ""
                        text: "music_note"
                        iconSize: 34
                        color: IslandStyle.textTertiary
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 2

                Label {
                    Layout.fillWidth: true
                    text: root.hasPlayer ? root.player.trackTitle : "Nothing playing"
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Label {
                    Layout.fillWidth: true
                    text: root.hasPlayer ? (root.player.trackArtist || "") : "Play something to see it here"
                    color: IslandStyle.textSecondary
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }
                RowLayout {
                    Layout.topMargin: 6
                    spacing: 4
                    IslandButton {
                        icon: "fast_rewind"; iconSize: 20
                        enabled: MprisController.canGoPrevious
                        onClicked: MprisController.previous()
                        tooltip: "Previous"
                    }
                    IslandButton {
                        icon: (root.player?.isPlaying ?? false) ? "pause" : "play_arrow"
                        iconSize: 26; size: 36
                        enabled: MprisController.canTogglePlaying
                        onClicked: MprisController.togglePlaying()
                        tooltip: (root.player?.isPlaying ?? false) ? "Pause" : "Play"
                    }
                    IslandButton {
                        icon: "fast_forward"; iconSize: 20
                        enabled: MprisController.canGoNext
                        onClicked: MprisController.next()
                        tooltip: "Next"
                    }
                }
                RowLayout {
                    visible: root.hasPlayer && (root.player?.length ?? 0) > 0
                    spacing: 8
                    Label { text: root.fmt(root.player?.position); font.pixelSize: 10; color: IslandStyle.textTertiary; font.features: { "tnum": 1 } }
                    Rectangle {
                        Layout.preferredWidth: 56
                        implicitHeight: 4
                        radius: 2
                        color: Qt.rgba(1, 1, 1, 0.16)
                        Rectangle {
                            height: parent.height
                            radius: 2
                            color: IslandStyle.textSecondary
                            width: parent.width * Math.min(1, (root.player?.position ?? 0) / Math.max(1, root.player?.length ?? 1))
                        }
                    }
                    Label { text: "-" + root.fmt((root.player?.length ?? 0) - (root.player?.position ?? 0)); font.pixelSize: 10; color: IslandStyle.textTertiary; font.features: { "tnum": 1 } }
                }
            }
        }

        Divider {}

        // ── Focus timer ──
        ColumnLayout {
            id: focus
            Layout.preferredWidth: 232
            Layout.fillHeight: true
            spacing: 4

            readonly property int minutes: Math.round(TimerService.focusTime / 60)

            RowLayout {
                spacing: 6
                Repeater {
                    model: ["Focus", "Break"]
                    delegate: Rectangle {
                        id: chip
                        required property string modelData
                        required property int index
                        readonly property bool on: (index === 1) === TimerService.pomodoroBreak
                        implicitWidth: chipText.implicitWidth + 22
                        implicitHeight: 24
                        radius: 12
                        color: on ? IslandStyle.orangeSoft : IslandStyle.surfaceHigh
                        Label {
                            id: chipText
                            anchors.centerIn: parent
                            text: chip.modelData
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            color: chip.on ? IslandStyle.orange : IslandStyle.textSecondary
                        }
                    }
                }
                Item { Layout.fillWidth: true }
                Label {
                    text: root.fmt(TimerService.pomodoroSecondsLeft)
                    color: TimerService.pomodoroBreak ? IslandStyle.green : IslandStyle.orange
                    font.pixelSize: 30
                    font.weight: Font.Medium
                    font.features: { "tnum": 1 }
                }
            }

            // Ruler: drag or scroll to pick the focus length (5–60 min) while the timer is stopped.
            Item {
                id: ruler
                Layout.fillWidth: true
                Layout.preferredHeight: 34
                readonly property real pxPerMin: 9
                readonly property real centerMin: dragArea.pressed ? dragArea.liveMin : focus.minutes
                clip: true
                opacity: TimerService.pomodoroRunning ? 0.45 : 1

                Repeater {
                    model: 56 // minutes 5..60
                    delegate: Item {
                        id: tick
                        required property int index
                        readonly property int minute: index + 5
                        readonly property bool major: minute % 5 === 0
                        readonly property bool current: minute === Math.round(ruler.centerMin)
                        x: ruler.width / 2 + (minute - ruler.centerMin) * ruler.pxPerMin
                        width: 1
                        height: ruler.height
                        visible: x > -20 && x < ruler.width + 20
                        Label {
                            visible: tick.major || tick.current
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 0
                            text: tick.minute
                            font.pixelSize: 10
                            font.weight: tick.current ? Font.Bold : Font.Normal
                            color: tick.current ? IslandStyle.text : IslandStyle.textTertiary
                            font.features: { "tnum": 1 }
                        }
                        Rectangle {
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 6
                            width: 1
                            height: tick.major ? 12 : 7
                            color: Qt.rgba(1, 1, 1, tick.major ? 0.5 : 0.25)
                        }
                    }
                }
                // Centre marker
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 6
                    width: 2; height: 16; radius: 1
                    color: IslandStyle.text
                }
                MaterialSymbol {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: -6
                    text: "arrow_drop_up"
                    iconSize: 16
                    fill: 1
                    color: IslandStyle.orange
                }
                // Edge fades
                Rectangle {
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                    width: 28
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: IslandStyle.base }
                        GradientStop { position: 1; color: "transparent" }
                    }
                }
                Rectangle {
                    anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
                    width: 28
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: "transparent" }
                        GradientStop { position: 1; color: IslandStyle.base }
                    }
                }

                MouseArea {
                    id: dragArea
                    anchors.fill: parent
                    enabled: !TimerService.pomodoroRunning
                    cursorShape: enabled ? Qt.SizeHorCursor : Qt.ArrowCursor
                    property real startX: 0
                    property real startMin: 0
                    property real liveMin: focus.minutes
                    onPressed: mouse => { startX = mouse.x; startMin = focus.minutes; liveMin = startMin; }
                    onPositionChanged: mouse => {
                        liveMin = Math.max(5, Math.min(60, startMin - (mouse.x - startX) / ruler.pxPerMin));
                    }
                    // Only a real change applies; a plain click must not reset a paused session.
                    onReleased: {
                        const next = Math.round(liveMin);
                        if (next === focus.minutes) return;
                        Config.options.timer.focus = next * 60;
                        TimerService.resetPomodoro();
                    }
                    onWheel: wheel => {
                        const next = Math.max(5, Math.min(60, focus.minutes + (wheel.angleDelta.y > 0 ? 1 : -1)));
                        Config.options.timer.focus = next * 60;
                        TimerService.resetPomodoro();
                    }
                }
            }

            RowLayout {
                spacing: 6
                IslandButton {
                    icon: TimerService.pomodoroRunning ? "pause" : "play_arrow"
                    label: TimerService.pomodoroRunning ? "Pause" : (TimerService.pomodoroSecondsLeft < TimerService.pomodoroLapDuration ? "Resume" : "Start Timer")
                    iconSize: 16
                    size: 30
                    color: IslandStyle.orange
                    background: IslandStyle.orangeSoft
                    hoverBackground: Qt.rgba(1, 0.62, 0.04, 0.28)
                    onClicked: TimerService.togglePomodoro()
                }
                IslandButton {
                    icon: "restart_alt"
                    iconSize: 17
                    color: IslandStyle.orange
                    background: IslandStyle.orangeSoft
                    hoverBackground: Qt.rgba(1, 0.62, 0.04, 0.28)
                    tooltip: "Reset timer"
                    onClicked: TimerService.resetPomodoro()
                }
            }
        }

        Divider {}

        // ── Shortcuts (`links` in the config: up to four) ──
        GridLayout {
            id: shortcuts
            readonly property var links: (Config.options.links ?? []).filter(l => l && (l.url || l.command)).slice(0, 4)
            visible: links.length > 0
            Layout.alignment: Qt.AlignVCenter
            columns: 2
            rowSpacing: 8
            columnSpacing: 8

            Repeater {
                model: shortcuts.links
                delegate: Controls.AbstractButton {
                    id: link
                    required property var modelData
                    implicitWidth: 44
                    implicitHeight: 44
                    hoverEnabled: true
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData.name || modelData.url || modelData.command
                    onClicked: Shortcuts.launch(modelData)

                    HoverHandler { cursorShape: Qt.PointingHandCursor }

                    background: Rectangle {
                        radius: 12
                        color: link.down ? IslandStyle.surfaceHigher : link.hovered ? IslandStyle.surfaceHigh : IslandStyle.surface
                        border.width: link.activeFocus ? 2 : 1
                        border.color: link.activeFocus ? IslandStyle.blue : IslandStyle.hairline
                        Behavior on color { ColorAnimation { duration: 120 } }
                    }
                    contentItem: MaterialSymbol {
                        horizontalAlignment: Text.AlignHCenter
                        text: link.modelData.icon || (link.modelData.url ? "link" : "terminal")
                        iconSize: 20
                        fill: 1
                        color: IslandStyle.text
                    }
                    StyledToolTip {
                        text: link.Accessible.name
                        extraVisibleCondition: link.hovered
                    }
                }
            }
        }

        Divider { visible: shortcuts.visible }

        // ── System: one row each, label + value + slim meter ──
        ColumnLayout {
            id: stats
            Layout.preferredWidth: 150
            Layout.fillWidth: false
            Layout.alignment: Qt.AlignVCenter
            spacing: 12
            StatRow {
                symbol: "memory"
                label: "CPU"
                level: ResourceUsage.cpuUsage
                accent: ResourceUsage.cpuUsage > 0.85 ? IslandStyle.red : IslandStyle.green
            }
            StatRow {
                symbol: "memory_alt"
                label: "Memory"
                level: ResourceUsage.memoryUsedPercentage
                accent: ResourceUsage.memoryUsedPercentage > 0.9 ? IslandStyle.red : IslandStyle.blue
            }
            StatRow {
                visible: Battery.available
                symbol: Battery.isCharging ? "battery_charging_full" : Battery.isLow ? "battery_alert" : "battery_full"
                label: Battery.isCharging ? "Charging" : "Battery"
                level: Battery.percentage
                accent: Battery.isCharging ? IslandStyle.green : Battery.isLow ? IslandStyle.red : IslandStyle.yellow
            }
        }

        Divider {}

        // ── Week strip ──
        MouseArea {
            id: weekStrip
            Layout.preferredWidth: 212
            Layout.fillHeight: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.openTab("calendar")
            Accessible.role: Accessible.Button
            Accessible.name: "Open calendar"

            readonly property date today: DateTime.clock.date
            readonly property var pending: Todo.list.filter(t => !t.done)

            ColumnLayout {
                anchors.fill: parent
                spacing: 6

                RowLayout {
                    spacing: 10
                    Label {
                        text: Qt.locale().toString(weekStrip.today, "MMM")
                        font.pixelSize: 20
                        font.weight: Font.Bold
                    }
                    Repeater {
                        model: 5
                        delegate: ColumnLayout {
                            id: day
                            required property int index
                            readonly property date d: new Date(weekStrip.today.getFullYear(), weekStrip.today.getMonth(), weekStrip.today.getDate() + index - 2)
                            readonly property bool isToday: index === 2
                            spacing: 0
                            Label {
                                Layout.alignment: Qt.AlignHCenter
                                text: Qt.locale().toString(day.d, "ddd").substring(0, day.isToday ? 3 : 1).toUpperCase()
                                font.pixelSize: 8
                                font.weight: Font.DemiBold
                                color: day.isToday ? IslandStyle.blue : IslandStyle.textTertiary
                            }
                            Label {
                                Layout.alignment: Qt.AlignHCenter
                                text: Qt.locale().toString(day.d, "dd")
                                font.pixelSize: day.isToday ? 17 : 13
                                font.weight: day.isToday ? Font.Bold : Font.Normal
                                color: day.isToday ? IslandStyle.blue : IslandStyle.textTertiary
                                font.features: { "tnum": 1 }
                            }
                        }
                    }
                }

                Item { Layout.fillHeight: true }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    MaterialSymbol {
                        text: weekStrip.pending.length > 0 ? "radio_button_unchecked" : "event_available"
                        iconSize: 15
                        color: IslandStyle.textSecondary
                    }
                    Label {
                        Layout.fillWidth: true
                        text: weekStrip.pending.length > 0 ? weekStrip.pending[0].content : "Nothing for today"
                        color: IslandStyle.textSecondary
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }
                }
                Label {
                    visible: weekStrip.pending.length > 1
                    text: `+${weekStrip.pending.length - 1} more to-dos`
                    color: IslandStyle.textTertiary
                    font.pixelSize: 11
                }
                Item { Layout.fillHeight: true }
            }
        }
    }

    // ── Inline pieces ──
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
            MaterialSymbol { text: stat.symbol; iconSize: 14; fill: 1; color: IslandStyle.textSecondary }
            StyledText {
                Layout.fillWidth: true
                text: stat.label
                color: IslandStyle.textSecondary
                font.pixelSize: 12
            }
            StyledText {
                text: `${Math.round(Math.max(0, Math.min(1, stat.level)) * 100)}%`
                color: IslandStyle.text
                font.pixelSize: 12
                font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
            }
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
