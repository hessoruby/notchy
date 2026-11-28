import QtQuick

/** Four bouncing bars for the collapsed media activity. Flat when paused. */
Row {
    id: root
    property bool playing: false
    property color color: IslandStyle.text
    property real maxHeight: 14

    spacing: 2.5
    height: maxHeight

    Repeater {
        model: 4
        delegate: Rectangle {
            id: bar
            required property int index
            property real level: 0.25
            anchors.bottom: parent.bottom
            anchors.bottomMargin: (root.maxHeight - height) / 2
            width: 3
            radius: 1.5
            color: root.color
            height: Math.max(3, root.maxHeight * (root.playing ? level : 0.22))
            Behavior on height { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }

            Timer {
                running: root.playing && root.visible
                repeat: true
                interval: 150 + bar.index * 37
                onTriggered: bar.level = 0.25 + Math.random() * 0.75
            }
        }
    }
}
