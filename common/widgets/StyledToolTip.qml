import QtQuick
import QtQuick.Controls

/** Small dark tooltip. Shown while `extraVisibleCondition` is true and `text` is not empty. */
ToolTip {
    id: root
    property bool extraVisibleCondition: true
    visible: extraVisibleCondition && text.length > 0
    delay: 500
    padding: 6
    leftPadding: 9
    rightPadding: 9

    background: Rectangle {
        color: "#1c1c1e"
        radius: 7
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.1)
    }
    contentItem: StyledText {
        text: root.text
        font.pixelSize: 12
        color: "white"
    }
}
