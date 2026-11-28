import QtQuick
import qs.services

/**
 * iPhone-style privacy dots beside the notch: green while a camera streams,
 * blue while the screen is shared over PipeWire, orange while a microphone records.
 */
Row {
    id: root
    spacing: 4

    readonly property var dots: {
        const d = [];
        if (Privacy.cameraActive) d.push({ color: IslandStyle.green, name: "Camera in use" });
        else if (Privacy.screenSharing) d.push({ color: IslandStyle.blue, name: "Screen is being shared" });
        if (Privacy.micActive) d.push({ color: IslandStyle.orange, name: "Microphone in use" });
        return d;
    }
    readonly property bool active: dots.length > 0

    Repeater {
        model: root.dots
        Rectangle {
            required property var modelData
            width: 7
            height: 7
            radius: 3.5
            color: modelData.color
            Accessible.role: Accessible.Indicator
            Accessible.name: modelData.name
        }
    }
}
