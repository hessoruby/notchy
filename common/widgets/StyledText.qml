import QtQuick
import qs.common

/** Text in Notchy's font (`appearance.fontFamily`, or the system default). */
Text {
    renderType: Text.NativeRendering
    verticalAlignment: Text.AlignVCenter
    color: "white"
    linkColor: Config.options.appearance.accent
    font {
        family: Config.options.appearance.fontFamily.length > 0 ? Config.options.appearance.fontFamily : Qt.application.font.family
        pixelSize: 14
        hintingPreference: Font.PreferDefaultHinting
    }
}
