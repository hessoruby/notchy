pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtMultimedia
import Quickshell
import Quickshell.Widgets
import qs.common
import qs.common.widgets

/**
 * Mirror tab: check your camera before a call. The camera stays off until you press
 * Start Mirror, and turns off again (camera light out) as soon as the island closes.
 */
IslandPage {
    id: root

    property bool on: false
    onActiveChanged: if (!active) on = false

    implicitWidth: 420
    implicitHeight: 236

    MediaDevices { id: devices }

    CaptureSession {
        camera: Camera {
            id: camera
            cameraDevice: devices.defaultVideoInput
            active: root.on && root.active
        }
        videoOutput: video
    }

    ClippingRectangle {
        anchors.fill: parent
        radius: 18
        color: IslandStyle.surface
        border.width: 1
        border.color: IslandStyle.hairline

        VideoOutput {
            id: video
            anchors.fill: parent
            fillMode: VideoOutput.PreserveAspectCrop
            visible: camera.active
            // A mirror, not a photo: flip it like the camera app does.
            transform: Scale { origin.x: video.width / 2; xScale: -1 }
        }

        ColumnLayout {
            anchors.centerIn: parent
            visible: !camera.active
            spacing: 10

            MaterialSymbol {
                Layout.alignment: Qt.AlignHCenter
                text: devices.videoInputs.length > 0 ? "photo_camera_front" : "no_photography"
                iconSize: 34
                color: IslandStyle.textSecondary
            }
            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: devices.videoInputs.length === 0 ? "No camera found"
                    : camera.error !== Camera.NoError ? camera.errorString
                    : "Check how you look before a call"
                color: IslandStyle.textSecondary
                font.pixelSize: 13
            }
            IslandButton {
                Layout.alignment: Qt.AlignHCenter
                visible: devices.videoInputs.length > 0
                label: "Start Mirror"
                icon: "videocam"
                size: 32
                background: IslandStyle.surfaceHigh
                onClicked: root.on = true
            }
        }

        IslandButton {
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: 10
            visible: camera.active
            icon: "videocam_off"
            size: 30
            background: Qt.rgba(0, 0, 0, 0.45)
            hoverBackground: Qt.rgba(0, 0, 0, 0.6)
            tooltip: "Turn the camera off"
            onClicked: root.on = false
        }
    }
}
