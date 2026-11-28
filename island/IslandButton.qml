import QtQuick
import qs.common
import qs.common.widgets

/** Flat icon (and optional label) button for the black island surface. */
MouseArea {
    id: root

    property string icon: ""
    property string label: ""
    property real iconSize: 18
    property real size: 30
    property bool filled: true
    property bool toggled: false
    property color color: IslandStyle.text
    property color background: "transparent"
    property color hoverBackground: Qt.rgba(1, 1, 1, 0.1)
    property color toggledBackground: Qt.rgba(1, 1, 1, 0.16)
    property real radius: height / 2
    property string tooltip: ""

    implicitHeight: size
    implicitWidth: label.length > 0 ? row.implicitWidth + 22 : size
    hoverEnabled: true
    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    opacity: enabled ? 1 : 0.35
    Accessible.role: Accessible.Button
    Accessible.name: tooltip.length > 0 ? tooltip : label

    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: root.toggled ? root.toggledBackground : root.containsMouse ? root.hoverBackground : root.background
        Behavior on color { ColorAnimation { duration: 140 } }
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        scale: root.pressed ? 0.9 : 1
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

        MaterialSymbol {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.icon.length > 0
            text: root.icon
            iconSize: root.iconSize
            fill: root.filled ? 1 : 0
            color: root.color
        }
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.label.length > 0
            text: root.label
            color: root.color
            font.pixelSize: 13
            font.weight: Font.DemiBold
        }
    }

    StyledToolTip {
        text: root.tooltip
        extraVisibleCondition: root.tooltip.length > 0 && root.containsMouse
    }
}
