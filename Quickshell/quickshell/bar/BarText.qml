// A clickable bar item: a glyph or short text, 6px each side
import QtQuick
import qs
import qs.widgets

MouseArea {
    id: root

    property string text
    property color color: Theme.primary
    property int size: 18
    property real hmargin: 6

    implicitWidth: label.implicitWidth + 2 * hmargin
    implicitHeight: 36
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton

    Txt {
        id: label
        anchors.centerIn: parent
        text: root.text
        color: root.color
        font.pixelSize: root.size
    }
}
