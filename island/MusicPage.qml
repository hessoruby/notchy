pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Widgets
import qs.services
import qs.common
import qs.common.widgets

/** Music tab: player, output device picker, and synced lyrics beside it. */
IslandPage {
    id: root

    readonly property var player: MprisController.activePlayer
    readonly property bool hasPlayer: (player?.trackTitle ?? "").length > 0
    property bool showLyrics: false
    property bool showOutputs: false

    readonly property real playerWidth: 380
    readonly property real lyricsWidth: 300

    implicitWidth: playerWidth + (showLyrics ? lyricsWidth + 22 : 0)
    implicitHeight: Math.max(playerColumn.implicitHeight, showLyrics ? 150 : 0)

    Binding { target: Lyrics; property: "wanted"; value: root.active && root.showLyrics; when: root.active }

    Timer {
        running: root.active && (root.player?.isPlaying ?? false)
        interval: root.showLyrics ? 250 : 1000
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            root.player.positionChanged();
            Lyrics.updatePosition(root.player.position);
        }
    }

    function fmt(seconds) {
        const s = Math.max(0, Math.floor(seconds || 0));
        return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`;
    }

    ColumnLayout {
        id: playerColumn
        width: root.playerWidth
        spacing: 10

        // Header
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            ClippingRectangle {
                Layout.preferredWidth: 58
                Layout.preferredHeight: 58
                radius: 12
                color: IslandStyle.surfaceHigh
                Image {
                    anchors.fill: parent
                    source: root.player?.trackArtUrl ?? ""
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: Qt.size(128, 128)
                    asynchronous: true
                }
                MaterialSymbol {
                    anchors.centerIn: parent
                    visible: (root.player?.trackArtUrl ?? "") === ""
                    text: "music_note"
                    iconSize: 26
                    color: IslandStyle.textTertiary
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                StyledText {
                    Layout.fillWidth: true
                    text: root.hasPlayer ? root.player.trackTitle : "Nothing playing"
                    color: IslandStyle.text
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                StyledText {
                    Layout.fillWidth: true
                    text: root.hasPlayer ? (root.player.trackArtist || root.player.identity || "") : "Start a player such as Spotify or a browser tab"
                    color: IslandStyle.textSecondary
                    font.pixelSize: 13
                    elide: Text.ElideRight
                }
            }
            IslandButton {
                Layout.alignment: Qt.AlignTop
                icon: "lyrics"
                iconSize: 17
                toggled: root.showLyrics
                enabled: root.hasPlayer
                tooltip: root.showLyrics ? "Hide lyrics" : "Show lyrics (looks the song up on lrclib.net)"
                onClicked: root.showLyrics = !root.showLyrics
            }
        }

        // Progress
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            enabled: root.hasPlayer && (root.player?.length ?? 0) > 0
            StyledText {
                text: root.fmt(seek.pressed ? seek.preview * (root.player?.length ?? 0) : root.player?.position)
                color: IslandStyle.textTertiary
                font.pixelSize: 11
                font.features: { "tnum": 1 }
            }
            MouseArea {
                id: seek
                Layout.fillWidth: true
                implicitHeight: 16
                hoverEnabled: true
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                property real preview: 0
                readonly property real progress: pressed ? preview
                    : Math.min(1, (root.player?.position ?? 0) / Math.max(1, root.player?.length ?? 1))
                Accessible.role: Accessible.Slider
                Accessible.name: "Seek"
                onPressed: mouse => preview = Math.max(0, Math.min(1, mouse.x / width))
                onPositionChanged: mouse => { if (pressed) preview = Math.max(0, Math.min(1, mouse.x / width)); }
                onReleased: {
                    if (root.player?.canSeek) root.player.position = preview * root.player.length;
                }

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: seek.containsMouse || seek.pressed ? 8 : 5
                    radius: height / 2
                    color: Qt.rgba(1, 1, 1, 0.16)
                    Behavior on height { NumberAnimation { duration: 140 } }
                    Rectangle {
                        height: parent.height
                        radius: parent.radius
                        width: parent.width * seek.progress
                        color: Qt.rgba(1, 1, 1, 0.85)
                    }
                }
            }
            StyledText {
                text: "-" + root.fmt((root.player?.length ?? 0) - (root.player?.position ?? 0))
                color: IslandStyle.textTertiary
                font.pixelSize: 11
                font.features: { "tnum": 1 }
            }
        }

        // Transport
        RowLayout {
            Layout.fillWidth: true
            IslandButton {
                icon: "shuffle"; iconSize: 19
                enabled: MprisController.shuffleSupported
                toggled: MprisController.hasShuffle
                tooltip: "Shuffle"
                onClicked: MprisController.setShuffle(!MprisController.hasShuffle)
            }
            Item { Layout.fillWidth: true }
            IslandButton {
                icon: "fast_rewind"; iconSize: 26; size: 40
                enabled: MprisController.canGoPrevious
                tooltip: "Previous"
                onClicked: MprisController.previous()
            }
            IslandButton {
                icon: (root.player?.isPlaying ?? false) ? "pause" : "play_arrow"
                iconSize: 32; size: 46
                background: Qt.rgba(1, 1, 1, 0.08)
                enabled: MprisController.canTogglePlaying
                tooltip: (root.player?.isPlaying ?? false) ? "Pause" : "Play"
                onClicked: MprisController.togglePlaying()
            }
            IslandButton {
                icon: "fast_forward"; iconSize: 26; size: 40
                enabled: MprisController.canGoNext
                tooltip: "Next"
                onClicked: MprisController.next()
            }
            Item { Layout.fillWidth: true }
            IslandButton {
                icon: "speaker"; iconSize: 19
                toggled: root.showOutputs
                tooltip: "Audio output"
                onClicked: root.showOutputs = !root.showOutputs
            }
        }

        // Output devices
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.showOutputs
            spacing: 2

            PwObjectTracker { objects: Audio.outputDevices }

            Rectangle {
                Layout.fillWidth: true
                Layout.bottomMargin: 4
                implicitHeight: 1
                color: Qt.rgba(1, 1, 1, 0.1)
            }
            StyledText {
                text: "Output"
                color: IslandStyle.textTertiary
                font.pixelSize: 11
                font.weight: Font.DemiBold
                Layout.leftMargin: 4
            }
            Repeater {
                model: Audio.outputDevices
                delegate: MouseArea {
                    id: device
                    required property var modelData
                    readonly property bool current: Audio.sink === modelData
                    Layout.fillWidth: true
                    implicitHeight: 34
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Audio.setDefaultSink(modelData)
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: Audio.friendlyDeviceName(modelData)

                    Rectangle {
                        anchors.fill: parent
                        radius: 10
                        color: device.containsMouse ? Qt.rgba(1, 1, 1, 0.07) : "transparent"
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 10
                        spacing: 10
                        Rectangle {
                            implicitWidth: 24; implicitHeight: 24; radius: 7
                            color: device.current ? IslandStyle.blue : IslandStyle.surfaceHigh
                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: (device.modelData.description ?? "").match(/hdmi|displayport/i) ? "tv"
                                    : (device.modelData.description ?? "").match(/headphone|headset|bluez|buds|airpods/i) ? "headphones" : "laptop"
                                iconSize: 15
                                fill: 1
                                color: IslandStyle.text
                            }
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: Audio.friendlyDeviceName(device.modelData)
                            color: IslandStyle.text
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }
                        MaterialSymbol {
                            visible: device.current
                            text: "check"
                            iconSize: 16
                            color: IslandStyle.text
                        }
                    }
                }
            }
        }
    }

    // Lyrics
    Item {
        id: lyricsPane
        x: root.playerWidth + 22
        width: root.lyricsWidth
        height: root.implicitHeight
        opacity: root.showLyrics ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

        Rectangle {
            x: -11
            width: 1
            height: parent.height
            color: Qt.rgba(1, 1, 1, 0.1)
        }

        StyledText {
            anchors.centerIn: parent
            width: parent.width - 20
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            visible: Lyrics.status !== "ready" && Lyrics.status !== "plain"
            text: Lyrics.status === "loading" ? "Finding lyrics…"
                : Lyrics.status === "missing" ? "No lyrics found for this song."
                : Lyrics.status === "error" ? "Couldn't reach lrclib.net. Lyrics will load when you're back online."
                : "Lyrics appear here."
            color: IslandStyle.textTertiary
            font.pixelSize: 13
        }

        ListView {
            id: lyricsList
            anchors.fill: parent
            visible: Lyrics.status === "ready"
            clip: true
            interactive: false
            model: Lyrics.lines
            currentIndex: Math.max(0, Lyrics.currentIndex)
            highlightRangeMode: ListView.StrictlyEnforceRange
            preferredHighlightBegin: height / 2 - 20
            preferredHighlightEnd: height / 2 + 20
            highlightMoveDuration: 420
            highlightMoveVelocity: -1
            spacing: 6

            delegate: StyledText {
                id: lyricLine
                required property var modelData
                required property int index
                readonly property int distance: Math.abs(index - Lyrics.currentIndex)
                width: lyricsList.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: modelData.text.length > 0 ? modelData.text : "♪"
                color: index === Lyrics.currentIndex ? IslandStyle.text : distance === 1 ? IslandStyle.textSecondary : IslandStyle.textTertiary
                font.pixelSize: index === Lyrics.currentIndex ? 15 : 13
                font.weight: index === Lyrics.currentIndex ? Font.Bold : Font.Medium
                Behavior on color { ColorAnimation { duration: 260 } }
            }

            // Fade top and bottom edges
            Rectangle {
                anchors { top: parent.top; left: parent.left; right: parent.right }
                height: 26
                gradient: Gradient {
                    GradientStop { position: 0; color: IslandStyle.base }
                    GradientStop { position: 1; color: "transparent" }
                }
            }
            Rectangle {
                anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                height: 26
                gradient: Gradient {
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.9) }
                }
            }
        }

        Flickable {
            anchors.fill: parent
            visible: Lyrics.status === "plain"
            clip: true
            contentHeight: plainLyrics.implicitHeight
            StyledText {
                id: plainLyrics
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: Lyrics.plainText
                color: IslandStyle.textSecondary
                font.pixelSize: 13
                lineHeight: 1.3
            }
        }
    }
}
