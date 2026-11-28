import QtQuick
import QtQuick.Controls.Basic as C

// Flat round icon (and optional label) button.
MouseArea {
    id: root
    property string icon: ""
    property string label: ""
    property real iconSize: 18
    property real size: 30
    property color color: Style.text
    property color background: "transparent"
    property color hoverBackground: Qt.rgba(1, 1, 1, 0.1)
    property real radius: height / 2
    property string tooltip: ""

    implicitHeight: size
    implicitWidth: label.length > 0 ? row.implicitWidth + 22 : size
    hoverEnabled: true
    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    opacity: enabled ? 1 : 0.35
    Accessible.role: Accessible.Button
    Accessible.name: tooltip.length > 0 ? tooltip : label
    Accessible.onPressAction: root.clicked(null)

    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: root.containsMouse ? root.hoverBackground : root.background
        Behavior on color { ColorAnimation { duration: 140 } }
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        scale: root.pressed ? 0.9 : 1
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
        Icon {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.icon.length > 0
            text: root.icon
            size: root.iconSize
            fill: 1
            color: root.color
        }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.label.length > 0
            text: root.label
            color: root.color
            font.weight: Font.DemiBold
        }
    }
    C.ToolTip {
        visible: root.tooltip.length > 0 && root.containsMouse
        delay: 500
        text: root.tooltip
        contentItem: Label { text: root.tooltip; font.pixelSize: 12 }
        background: Rectangle { color: Style.surfaceSolid; radius: 7; border.width: 1; border.color: Style.hairline }
    }
}
