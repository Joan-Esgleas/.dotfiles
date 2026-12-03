// A glyph button (header buttons, row actions). off: dimmed
import QtQuick
import qs

Clickable {
    id: root

    property string icon
    property bool off: false
    property int size: 18
    property color iconColor: off ? Theme.outline : Theme.primary

    hpad: 8
    vpad: 4

    Txt {
        text: root.icon
        font.pixelSize: root.size
        color: root.iconColor
    }
}
