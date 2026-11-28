import QtQuick

// A Material Symbols icon by name, e.g. "play_arrow" (needs the Material Symbols Rounded font).
Text {
    property real size: 18
    property real fill: 0
    color: Style.text
    verticalAlignment: Text.AlignVCenter
    horizontalAlignment: Text.AlignHCenter
    font.family: Style.iconFont
    font.pixelSize: size
    font.variableAxes: ({ "FILL": Math.round(fill * 10) / 10, "opsz": Math.max(20, Math.min(48, size)) })
    renderType: Text.QtRendering
}
