// A menu's box, like the bar: dark background with the wallpaper's hue inside a
// primary -> tertiary gradient border. Children are laid out in a column contentWidth wide.
// translucent: see-through background, blurred by Hyprland (the launcher; not in Sway)
import QtQuick
import QtQuick.Layouts
import qs

Item {
    id: root

    default property alias content: body.data
    property bool translucent: false
    property real contentWidth: 400
    property real padding: 16
    property real border: 3
    property real radius: Theme.radius + border

    implicitWidth: contentWidth + 2 * (border + padding)
    implicitHeight: body.implicitHeight + 2 * (border + padding)

    GradientShape {
        anchors.fill: parent
        radius: root.radius
        thickness: root.border
        from: Theme.alpha(Theme.primary, root.translucent ? 0.9 : 0.93)
        to: Theme.alpha(Theme.tertiary, root.translucent ? 0.9 : 0.93)
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: root.border
        radius: root.radius - root.border
        color: root.translucent ? Theme.alpha(Theme.bg, 0.6) : Theme.bg
    }

    ColumnLayout {
        id: body
        x: root.border + root.padding
        y: root.border + root.padding
        width: root.contentWidth
        spacing: 0
    }
}
