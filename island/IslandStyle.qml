pragma Singleton

import QtQuick
import Quickshell
import qs.common
import qs.services

/**
 * Palette, sizes and motion for the notch. Sizes, the accent and glass come from the
 * `appearance` section of the config; the rest is fixed so the notch always reads as black
 * hardware. When open it turns to glass, with the wallpaper glowing through (GlassBackdrop).
 */
Singleton {
    // Black by default (`appearance.background`).
    readonly property color base: /^#([0-9a-f]{6})$/i.test(Config.options.appearance.background) ? Config.options.appearance.background : "#000000"
    readonly property color rim: Qt.rgba(1, 1, 1, 0.08)
    // Surfaces inside the open island are translucent white, so they read as glass
    // over the blurred wallpaper and as plain greys over the black top.
    readonly property color surface: Qt.rgba(1, 1, 1, 0.07)
    readonly property color surfaceHigh: Qt.rgba(1, 1, 1, 0.13)
    readonly property color surfaceHigher: Qt.rgba(1, 1, 1, 0.2)
    readonly property color surfaceSolid: "#1c1c1e" // menus and popovers stay solid
    readonly property color hairline: Qt.rgba(1, 1, 1, 0.09)

    readonly property color text: "#ffffff"
    readonly property color textSecondary: Qt.rgba(1, 1, 1, 0.66)
    readonly property color textTertiary: Qt.rgba(1, 1, 1, 0.42)

    readonly property color orange: "#ff9f0a"
    readonly property color orangeSoft: Qt.rgba(1, 0.62, 0.04, 0.18)
    // `appearance.accent`; an invalid colour falls back to blue.
    readonly property color blue: Config.options.appearance.accent.length > 0 ? Config.options.appearance.accent : "#0a84ff"
    readonly property color green: "#30d158"
    readonly property color yellow: "#ffd60a"
    readonly property color red: "#ff453a"

    readonly property real pillHeight: Math.max(24, Math.min(56, Config.options.appearance.pillHeight))
    readonly property real idleWidth: Math.max(pillHeight * 2, Config.options.appearance.idleWidth)
    readonly property real topGap: Math.max(0, Config.options.position.offsetY) // gap below the screen edge
    // Soft corners on the closed notch (`appearance.pillRadius`); half the height = a full capsule.
    readonly property real collapsedRadius: Math.max(0, Math.min(pillHeight / 2, Config.options.appearance.pillRadius))
    readonly property real expandedRadius: Math.max(0, Config.options.appearance.expandedRadius)
    readonly property real earRadius: 9

    // Liquid Glass. The open panel is black where it meets the top of the screen and
    // clears towards the bottom edge, over a blurred copy of the wallpaper (GlassBackdrop).
    readonly property bool glass: Config.options.appearance.glass
    // Glass needs a wallpaper image behind it; without one it would show whatever window is
    // under the notch and make the panel hard to read, so the panel stays solid.
    readonly property bool hasWallpaper: /\.(png|jpe?g|webp|bmp|avif)$/i.test(Wallpaper.path)
    readonly property real glassStrength: hasWallpaper ? 1 : 0
    readonly property real glassMidAlpha: 0.52
    readonly property real glassBottomAlpha: 0.24
    readonly property color glassRim: Qt.rgba(1, 1, 1, 0.11)
    readonly property color dock: Qt.rgba(0.07, 0.07, 0.08, glass && hasWallpaper ? 0.62 : 0.94)

    // Motion. Opening springs with a little overshoot;
    // closing settles without bounce.
    readonly property list<real> springOpen: [0.22, 1.28, 0.36, 1, 1, 1]
    readonly property int springOpenDuration: 460
    readonly property list<real> settleClose: [0.4, 0, 0.12, 1, 1, 1]
    readonly property int settleCloseDuration: 320
    readonly property list<real> fade: [0.2, 0, 0, 1, 1, 1]
    readonly property int fadeDuration: 200
    // Live activities pop in with a light bounce and leave without one.
    readonly property list<real> pop: [0.3, 1.45, 0.5, 1, 1, 1]
    readonly property int popDuration: 380
}
