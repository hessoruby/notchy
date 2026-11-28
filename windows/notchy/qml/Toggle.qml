import QtQuick

// On/off switch.
MouseArea {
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
        color: sw.checked ? Style.green : Style.surfaceHigher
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
