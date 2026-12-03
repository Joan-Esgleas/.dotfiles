// Icon + title (+ subtitle) on the left, the children (buttons) on the right
import QtQuick
import QtQuick.Layouts
import qs

RowLayout {
    id: root

    default property alias buttons: right.data
    property string icon
    property string title
    property string sub: ""

    Layout.fillWidth: true
    Layout.bottomMargin: 4
    spacing: 0

    Txt {
        text: root.icon
        color: Theme.primary
        font.pixelSize: 22
        Layout.rightMargin: 10
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 0

        Txt {
            Layout.fillWidth: true
            text: root.title
            color: Theme.primary
            font.pixelSize: 18
        }
        Txt {
            Layout.fillWidth: true
            visible: root.sub !== ""
            text: root.sub
            color: Theme.dim
            font.pixelSize: 12
            font.bold: false
        }
    }

    RowLayout {
        id: right
        spacing: 2
    }
}
