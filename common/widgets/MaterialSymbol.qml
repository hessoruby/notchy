import QtQuick
import qs.common

/**
 * A Material Symbols icon by name, e.g. "play_arrow".
 * Needs the "Material Symbols Rounded" variable font (or set `appearance.iconFont`).
 */
StyledText {
    property real iconSize: 16
    property real fill: 0
    readonly property real truncatedFill: Math.round(fill * 10) / 10

    font {
        family: Config.options.appearance.iconFont
        pixelSize: iconSize
        hintingPreference: Font.PreferNoHinting
        weight: Font.Normal + (Font.DemiBold - Font.Normal) * truncatedFill
        variableAxes: ({ "FILL": truncatedFill, "opsz": iconSize })
    }
}
