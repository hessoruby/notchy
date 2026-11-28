import QtQuick

// Four bouncing bars while music plays.
Row {
    id: root
    property bool playing: false
    spacing: 2
    height: 14
    Repeater {
        model: 4
        Rectangle {
            id: bar
            required property int index
            width: 3
            radius: 1.5
            anchors.bottom: parent.bottom
            color: Style.text
            height: root.playing ? 4 : 3
            SequentialAnimation on height {
                running: root.playing
                loops: Animation.Infinite
                NumberAnimation { to: 6 + (bar.index * 5) % 9; duration: 260 + bar.index * 70; easing.type: Easing.InOutSine }
                NumberAnimation { to: 3 + bar.index % 2; duration: 240 + bar.index * 50; easing.type: Easing.InOutSine }
            }
        }
    }
}
