import QtQuick
import QtQuick.Controls as Controls

Controls.TextField {
        color: IslandStyle.text
        placeholderTextColor: IslandStyle.textSecondary
        font.pixelSize: 13
        selectByMouse: true
        implicitHeight: 34
        leftPadding: 10
        rightPadding: 10
        background: Rectangle {
            radius: 8
            color: IslandStyle.surface
            border.width: parent.activeFocus ? 1 : 0
            border.color: IslandStyle.blue
        }
    }
