pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

/** Default PipeWire output, and the list of output devices. */
Singleton {
    id: root

    readonly property bool ready: Pipewire.defaultAudioSink?.ready ?? false
    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property real value: sink?.audio?.volume ?? 0

    readonly property list<var> outputDevices: Pipewire.nodes.values.filter(node => node.isSink && node.audio && !node.isStream)

    function friendlyDeviceName(node): string {
        return node?.nickname || node?.description || node?.name || "Unknown";
    }
    function setDefaultSink(node): void {
        Pipewire.preferredDefaultAudioSink = node;
    }

    PwObjectTracker {
        objects: [root.sink]
    }
}
