pragma Singleton
pragma ComponentBehavior: Bound
import qs.common
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

/**
 * Screensharing, mic and camera activity, for the island's privacy dots.
 */
Singleton {
    id: root

    // Something is reading a PipeWire video source (screen share, or a PipeWire camera).
    // (PipeWire's lists are empty for a moment at start-up, hence the guards.)
    readonly property bool screenSharing: (Pipewire.linkGroups?.values ?? []).some(pwlg => pwlg?.source?.type === PwNodeType.VideoSource) === true
    // An app is recording from a microphone.
    readonly property bool micActive: (Pipewire.linkGroups?.values ?? []).some(pwlg => pwlg?.source?.type === PwNodeType.AudioSource && pwlg?.target?.type === PwNodeType.AudioInStream) === true
    // A webcam is streaming. Holding /dev/videoN open is not enough (Qt keeps it open to list
    // cameras); a streaming process maps the device's buffers, so look for that mapping.
    property bool cameraActive: false

    Process {
        id: cameraProbe
        command: ["sh", "-c", "for p in $(fuser /dev/video* 2>/dev/null); do grep -qs /dev/video /proc/$p/maps && { echo 1; exit 0; }; done; echo 0"]
        stdout: StdioCollector {
            onStreamFinished: root.cameraActive = text.trim() === "1"
        }
    }
    Timer {
        interval: 3000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!cameraProbe.running) cameraProbe.running = true
    }
}
