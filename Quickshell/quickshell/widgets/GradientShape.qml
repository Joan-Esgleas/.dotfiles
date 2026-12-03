// A rounded rectangle painted with Hyprland's border gradient (primary -> tertiary).
// thickness > 0: only a rounded ring that wide (a border), the inside left empty.
// angle: 45 (bottom left -> top right, like CSS 45deg) or 90 (left -> right)
import QtQuick
import QtQuick.Shapes
import qs

Shape {
    id: root

    property real radius: 10
    property real thickness: 0
    property color from: Theme.primary
    property color to: Theme.tertiary
    property int angle: 45

    readonly property string svg: rect(0, 0, width, height, radius)
        + (thickness > 0 ? rect(thickness, thickness, width - 2 * thickness, height - 2 * thickness,
                                Math.max(0, radius - thickness)) : "")

    function rect(x, y, w, h, r) {
        if (w <= 0 || h <= 0)
            return ""
        r = Math.max(0, Math.min(r, w / 2, h / 2))
        return `M ${x + r} ${y} H ${x + w - r} A ${r} ${r} 0 0 1 ${x + w} ${y + r} `
             + `V ${y + h - r} A ${r} ${r} 0 0 1 ${x + w - r} ${y + h} `
             + `H ${x + r} A ${r} ${r} 0 0 1 ${x} ${y + h - r} `
             + `V ${y + r} A ${r} ${r} 0 0 1 ${x + r} ${y} Z `
    }

    preferredRendererType: Shape.CurveRenderer

    ShapePath {
        strokeWidth: -1
        strokeColor: "transparent"
        fillRule: ShapePath.OddEvenFill
        fillGradient: LinearGradient {
            x1: 0
            y1: root.angle === 90 ? 0 : root.height
            x2: root.width
            y2: 0
            GradientStop { position: 0; color: root.from }
            GradientStop { position: 1; color: root.to }
        }
        PathSvg { path: root.svg }
    }
}
