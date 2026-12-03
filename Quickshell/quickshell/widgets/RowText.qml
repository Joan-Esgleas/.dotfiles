// A row's title and (optional) gray line under it, filling the row's free width
import QtQuick
import QtQuick.Layouts
import qs

ColumnLayout {
    id: root

    property string text
    property string sub: ""
    property bool strong: false       // bold (the row is active)
    property color color: Theme.text
    property bool wrapSub: false

    Layout.fillWidth: true
    spacing: 0

    Txt {
        Layout.fillWidth: true
        text: root.text
        font.bold: root.strong
        color: root.color
    }
    Txt {
        Layout.fillWidth: true
        visible: root.sub !== ""
        text: root.sub
        color: Theme.dim
        font.pixelSize: 11
        font.bold: false
        wrapMode: root.wrapSub ? Text.WordWrap : Text.NoWrap
    }
}
