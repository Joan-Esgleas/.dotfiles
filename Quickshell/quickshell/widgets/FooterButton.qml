// The wide button at the bottom of a menu ("Network settings")
import QtQuick
import QtQuick.Layouts
import qs

Clickable {
    id: root

    property string text

    Layout.fillWidth: true
    Layout.topMargin: 12
    vpad: 8
    baseColor: Theme.card

    Txt {
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
        text: root.text
        color: root.hovered ? Theme.primary : Theme.dim
    }
}
