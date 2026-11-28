pragma Singleton
import QtQuick

// Palette, sizes and motion. Sizes and the accent come from the config (`appearance`);
// the rest is fixed so the notch always reads as black hardware.
QtObject {
    readonly property var a: config.options.appearance

    // Black by default (`appearance.background`).
    readonly property color base: /^#[0-9a-f]{6}$/i.test(a.background) ? a.background : "#000000"
    readonly property color rim: Qt.rgba(1, 1, 1, 0.08)
    readonly property color surface: Qt.rgba(1, 1, 1, 0.07)
    readonly property color surfaceHigh: Qt.rgba(1, 1, 1, 0.13)
    readonly property color surfaceHigher: Qt.rgba(1, 1, 1, 0.2)
    readonly property color surfaceSolid: "#1c1c1e"
    readonly property color hairline: Qt.rgba(1, 1, 1, 0.09)
    readonly property color text: "#ffffff"
    readonly property color textSecondary: Qt.rgba(1, 1, 1, 0.66)
    readonly property color textTertiary: Qt.rgba(1, 1, 1, 0.42)
    readonly property color orange: "#ff9f0a"
    readonly property color orangeSoft: Qt.rgba(1, 0.62, 0.04, 0.18)
    readonly property color green: "#30d158"
    readonly property color yellow: "#ffd60a"
    readonly property color red: "#ff453a"
    readonly property color accent: /^#([0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})$/i.test(a.accent) ? a.accent : "#0a84ff"

    readonly property string font: a.fontFamily.length > 0 ? a.fontFamily : Qt.application.font.family
    readonly property string iconFont: a.iconFont

    readonly property real pillHeight: a.pillHeight
    readonly property real idleWidth: a.idleWidth
    readonly property real expandedRadius: a.expandedRadius
    readonly property real collapsedRadius: Math.min(pillHeight / 2, a.pillRadius)
    readonly property real topGap: config.options.position.offsetY

    // Glass needs an image behind it; without one the panel stays solid so text stays readable.
    readonly property string wallpaper: {
        const p = (a.wallpaperPath || "").replace(/^file:\/\//, "");
        return p.length > 0 ? p : systemWallpaper;
    }
    readonly property bool glass: a.glass
    readonly property real glassStrength: wallpaper.length > 0 ? 1 : 0
    readonly property color glassRim: Qt.rgba(1, 1, 1, 0.11)
    readonly property color dock: Qt.rgba(0.07, 0.07, 0.08, glass && wallpaper.length > 0 ? 0.62 : 0.94)

    readonly property list<real> springOpen: [0.22, 1.28, 0.36, 1, 1, 1]
    readonly property int springOpenDuration: 460
    readonly property list<real> settleClose: [0.4, 0, 0.12, 1, 1, 1]
    readonly property int settleCloseDuration: 320
    readonly property list<real> fade: [0.2, 0, 0, 1, 1, 1]
    readonly property list<real> pop: [0.3, 1.45, 0.5, 1, 1, 1]
    readonly property int popDuration: 380
}
