pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.common
import qs.common.widgets

/**
 * Tray tab: a shelf for files. Drop files on the island to park them here,
 * drag them back out into any app, click to open.
 */
IslandPage {
    id: root

    implicitWidth: 500
    implicitHeight: 150

    // A file is being dragged over the island; dragX is in this page's coordinates.
    property bool dragging: false
    property real dragX: -1
    readonly property real phoneZoneWidth: 120
    function inPhoneZone(x: real): bool { return Config.options.phone.enabled && x >= width - phoneZoneWidth; }
    readonly property bool phoneHot: dragging && inPhoneZone(dragX)
    onDraggingChanged: if (dragging && Config.options.phone.enabled) PhoneShare.refresh()

    // Result of the last send, shown in the header for a few seconds.
    property string shareStatus: ""
    property bool shareOk: true
    Connections {
        target: PhoneShare
        function onResult(ok, message) {
            root.shareOk = ok;
            root.shareStatus = message;
            shareStatusTimer.restart();
        }
    }
    Timer { id: shareStatusTimer; interval: 4000; onTriggered: root.shareStatus = "" }

    function iconFor(path) {
        const ext = path.split(".").pop().toLowerCase();
        if (["png", "jpg", "jpeg", "gif", "webp", "bmp", "svg", "avif"].includes(ext)) return "image";
        if (["mp4", "mkv", "webm", "mov", "avi"].includes(ext)) return "movie";
        if (["mp3", "flac", "wav", "ogg", "m4a", "opus"].includes(ext)) return "music_note";
        if (["pdf"].includes(ext)) return "picture_as_pdf";
        if (["zip", "tar", "gz", "xz", "7z", "rar", "zst"].includes(ext)) return "folder_zip";
        if (["doc", "docx", "odt", "txt", "md", "rtf"].includes(ext)) return "description";
        if (["js", "ts", "qml", "py", "rs", "go", "java", "c", "cpp", "sh", "json", "html", "css"].includes(ext)) return "code";
        return "draft";
    }
    function isImage(path) { return iconFor(path) === "image"; }
    function baseName(path) { return path.substring(path.lastIndexOf("/") + 1); }
    // Encode each segment so names with #, ? or spaces still make valid file URLs.
    function fileUrl(path) { return "file://" + path.split("/").map(encodeURIComponent).join("/"); }

    ColumnLayout {
        anchors.fill: parent
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            StyledText {
                text: "Files Tray"
                color: IslandStyle.text
                font.pixelSize: 13
                font.weight: Font.Bold
            }
            StyledText {
                visible: FileShelf.files.length > 0
                text: FileShelf.files.length
                color: IslandStyle.textTertiary
                font.pixelSize: 12
                font.features: { "tnum": 1 }
            }
            Item { Layout.fillWidth: true }
            StyledText {
                visible: root.shareStatus.length > 0 || PhoneShare.busy
                text: PhoneShare.busy ? "Sending to phone…" : root.shareStatus
                color: PhoneShare.busy || root.shareOk ? IslandStyle.textSecondary : IslandStyle.orange
                font.pixelSize: 12
            }
            IslandButton {
                visible: FileShelf.files.length > 0
                label: "Clear"
                size: 24
                color: IslandStyle.textSecondary
                onClicked: FileShelf.clear()
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // Empty state: a dashed drop target
            Item {
                id: emptyState
                anchors.fill: parent
                visible: FileShelf.files.length === 0
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: Qt.rgba(1, 1, 1, 0.18)
                        strokeWidth: 1.5
                        strokeStyle: ShapePath.DashLine
                        dashPattern: [4, 4]
                        fillColor: Qt.rgba(1, 1, 1, 0.02)
                        PathRectangle { x: 1; y: 1; width: emptyState.width - 2; height: emptyState.height - 2; radius: 16 }
                    }
                }
                Column {
                    anchors.centerIn: parent
                    spacing: 4
                    MaterialSymbol {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "move_to_inbox"
                        iconSize: 26
                        color: IslandStyle.textTertiary
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "Drop files on the notch to keep them here"
                        color: IslandStyle.textSecondary
                        font.pixelSize: 12
                    }
                }
            }

            ListView {
                id: list
                anchors.fill: parent
                visible: FileShelf.files.length > 0
                orientation: ListView.Horizontal
                spacing: 8
                clip: true
                model: FileShelf.files
                boundsBehavior: Flickable.StopAtBounds

                add: Transition { NumberAnimation { properties: "opacity,scale"; from: 0.6; to: 1; duration: 220; easing.type: Easing.OutBack } }
                remove: Transition { NumberAnimation { properties: "opacity"; to: 0; duration: 140 } }
                displaced: Transition { NumberAnimation { properties: "x"; duration: 220; easing.type: Easing.OutCubic } }

                delegate: MouseArea {
                    id: tile
                    required property string modelData
                    width: 92
                    height: list.height
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    drag.target: dragProxy
                    onClicked: FileShelf.open(modelData)
                    Accessible.role: Accessible.Button
                    Accessible.name: `Open ${root.baseName(modelData)}`

                    // Invisible proxy so the file can be dragged out to other apps.
                    Item {
                        id: dragProxy
                        width: 1; height: 1
                        Drag.active: tile.drag.active
                        Drag.dragType: Drag.Automatic
                        Drag.supportedActions: Qt.CopyAction
                        Drag.mimeData: ({ "text/uri-list": root.fileUrl(tile.modelData) })
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: 14
                        color: tile.containsMouse ? IslandStyle.surfaceHigh : IslandStyle.surface
                        border.width: 1
                        border.color: IslandStyle.hairline
                        Behavior on color { ColorAnimation { duration: 140 } }
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 6

                        ClippingRectangle {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: 48
                            Layout.preferredHeight: 48
                            radius: 10
                            color: IslandStyle.surfaceHigher
                            Image {
                                anchors.fill: parent
                                visible: root.isImage(tile.modelData)
                                source: visible ? root.fileUrl(tile.modelData) : ""
                                fillMode: Image.PreserveAspectCrop
                                sourceSize: Qt.size(96, 96)
                                asynchronous: true
                            }
                            MaterialSymbol {
                                anchors.centerIn: parent
                                visible: !root.isImage(tile.modelData)
                                text: root.iconFor(tile.modelData)
                                iconSize: 24
                                fill: 1
                                color: IslandStyle.textSecondary
                            }
                        }
                        StyledText {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: root.baseName(tile.modelData)
                            color: IslandStyle.text
                            font.pixelSize: 11
                            wrapMode: Text.WrapAnywhere
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                    }

                    IslandButton {
                        anchors { top: parent.top; right: parent.right; margins: 4 }
                        visible: tile.containsMouse
                        icon: "close"
                        size: 20
                        iconSize: 13
                        background: IslandStyle.surfaceHigher
                        tooltip: "Remove from tray"
                        onClicked: FileShelf.remove(tile.modelData)
                    }
                }
            }
        }
    }

    // While dragging: drop on this zone to send to the phone (KDE Connect) instead of the Tray.
    Rectangle {
        id: phoneZone
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
        width: root.phoneZoneWidth
        radius: 18
        color: root.phoneHot ? Qt.rgba(0.04, 0.52, 1, 0.28) : IslandStyle.surfaceSolid
        border.width: 1.5
        border.color: root.phoneHot ? IslandStyle.blue : IslandStyle.hairline
        opacity: root.dragging && Config.options.phone.enabled ? 1 : 0
        visible: opacity > 0
        scale: root.phoneHot ? 1.03 : 1
        Behavior on opacity { NumberAnimation { duration: 160 } }
        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: 140 } }

        Column {
            anchors.centerIn: parent
            width: parent.width - 16
            spacing: 4
            MaterialSymbol {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "smartphone"
                iconSize: 28
                fill: 1
                color: root.phoneHot ? IslandStyle.text : IslandStyle.textSecondary
            }
            StyledText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: "Send to phone"
                color: IslandStyle.text
                font.pixelSize: 12
                font.weight: Font.DemiBold
            }
            StyledText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: PhoneShare.deviceName || "No phone connected"
                elide: Text.ElideRight
                color: PhoneShare.deviceName ? IslandStyle.textSecondary : IslandStyle.orange
                font.pixelSize: 11
            }
        }
    }
}
