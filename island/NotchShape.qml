import QtQuick
import QtQuick.Shapes

/**
 * Notch silhouette: flat top glued to the screen edge, rounded bottom corners,
 * and concave "ears" that flare into the top edge (the MacBook notch look).
 * The shape's own width includes both ears.
 */
Shape {
    id: root

    property real bottomRadius: 16
    property real earRadius: 8
    property color color: "#000000"
    // Fraction of the height where the bottom fade starts, and the alpha it fades to.
    // fadeTo = 1 keeps the fill solid.
    property real fadeStart: 0.62
    property real fadeTo: 1

    readonly property real e: Math.max(0, Math.min(earRadius, width / 4, height / 2))
    readonly property real r: Math.max(0, Math.min(bottomRadius, (width - 2 * e) / 2, height - e))

    preferredRendererType: Shape.CurveRenderer
    antialiasing: true

    ShapePath {
        strokeWidth: -1
        strokeColor: "transparent"
        pathHints: ShapePath.PathSolid & ShapePath.PathNonIntersecting
        fillGradient: LinearGradient {
            x1: 0; y1: 0
            x2: 0; y2: root.height
            GradientStop { position: 0; color: root.color }
            GradientStop { position: root.fadeStart; color: root.color }
            GradientStop { position: 1; color: Qt.rgba(root.color.r, root.color.g, root.color.b, root.color.a * root.fadeTo) }
        }

        startX: 0; startY: 0
        // Left ear: concave quarter circle down into the body
        PathArc { x: root.e; y: root.e; radiusX: root.e; radiusY: root.e; direction: PathArc.Clockwise }
        PathLine { x: root.e; y: root.height - root.r }
        PathArc { x: root.e + root.r; y: root.height; radiusX: root.r; radiusY: root.r; direction: PathArc.Counterclockwise }
        PathLine { x: root.width - root.e - root.r; y: root.height }
        PathArc { x: root.width - root.e; y: root.height - root.r; radiusX: root.r; radiusY: root.r; direction: PathArc.Counterclockwise }
        PathLine { x: root.width - root.e; y: root.e }
        // Right ear
        PathArc { x: root.width; y: 0; radiusX: root.e; radiusY: root.e; direction: PathArc.Clockwise }
        PathLine { x: 0; y: 0 }
    }
}
