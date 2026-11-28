import QtQuick

/** One-value line graph; `values` are 0..1. */
Canvas {
    id: root

    enum Alignment { Left, Right }

    required property list<real> values
    property int points: values.length
    property color color: "#30d158"
    property real fillOpacity: 0.5
    property var alignment: Graph.Alignment.Left

    onValuesChanged: root.requestPaint()
    onPaint: {
        const ctx = getContext("2d");
        ctx.clearRect(0, 0, width, height);
        if (!root.values || root.values.length < 2) return;

        const n = root.points;
        const dx = width / (n - 1);
        ctx.strokeStyle = root.color;
        ctx.fillStyle = Qt.rgba(root.color.r, root.color.g, root.color.b, root.fillOpacity);
        ctx.lineWidth = 2;
        ctx.beginPath();
        for (let i = 0; i < n; ++i) {
            const valueIndex = (root.alignment === Graph.Alignment.Right) ? root.values.length - n + i : i;
            if (valueIndex < 0 || valueIndex >= root.values.length) continue;
            const x = i * dx;
            const y = height - root.values[valueIndex] * height;
            if (valueIndex === 0) {
                ctx.moveTo(x, height);
                ctx.lineTo(x, y);
            } else {
                ctx.lineTo(x, y);
            }
        }
        ctx.stroke();
        ctx.lineTo(width, height);
        ctx.fill();
    }
}
