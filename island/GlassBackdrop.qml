import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import qs.common
import qs.services

/**
 * Liquid Glass without compositor blur: a soft, blurred copy of the wallpaper,
 * aligned to where this item sits on screen, so the wallpaper glows through the
 * island the way compositor blur would, without needing it: one small cached texture.
 * The image is `appearance.wallpaperPath`, or the one swww / hyprpaper shows (see Wallpaper).
 *
 * Set `screenX`/`screenY` to this item's position on the screen and
 * `screenWidth`/`screenHeight` to the screen size.
 */
ClippingRectangle {
    id: root

    property real screenX: 0
    property real screenY: 0
    property real screenWidth: 1920
    property real screenHeight: 1080

    readonly property string wallpaper: {
        const path = Wallpaper.path;
        return /\.(png|jpe?g|webp|bmp|avif)$/i.test(path) ? path : "";
    }
    readonly property bool ready: wall.status === Image.Ready

    color: "transparent"

    Image {
        id: wall
        x: -root.screenX
        y: -root.screenY
        width: root.screenWidth
        height: root.screenHeight
        source: root.wallpaper.length > 0 ? `file://${root.wallpaper}` : ""
        // Decoded small on purpose: it is blurred anyway, and stays cheap to keep around.
        sourceSize: Qt.size(480, 270)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        smooth: true
        visible: root.ready

        // The source never changes while shown, so the blurred texture is rendered once.
        layer.enabled: true
        layer.textureSize: Qt.size(640, 360)
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 48
            blur: 1
            saturation: 0.6
            brightness: 0.02
        }
    }
}
