// One row when folded; click it to unfold the children under it. Menus remembers it by
// `key` while the shell runs, like the eww menus did.
import QtQuick
import QtQuick.Layouts
import qs
import qs.services

ColumnLayout {
    id: root

    default property alias content: body.data
    property string key
    property string title
    property string sub: ""
    property string icon: ""
    property string value: ""       // gray text before the count
    property string count: ""       // a pill with this text ("" = none)
    readonly property bool open: Menus.isUnfolded(key)

    Layout.fillWidth: true
    spacing: 0

    Clickable {
        Layout.fillWidth: true
        active: root.open
        onClicked: Menus.setUnfolded(root.key, !root.open)

        RowIcon {
            visible: root.icon !== ""
            text: root.icon
            color: root.open ? Theme.primary : Theme.dim
        }
        RowText {
            text: root.title
            sub: root.sub
            strong: root.open
        }
        Txt {
            visible: root.value !== ""
            text: root.value
            color: Theme.dim
            font.pixelSize: 12
            font.bold: false
        }
        Count {
            visible: root.count !== ""
            text: root.count
            Layout.rightMargin: 0
        }
        Txt {
            text: root.open ? "󰅀" : "󰅂"
            color: Theme.primary
            font.pixelSize: 16
        }
    }

    Item {
        Layout.fillWidth: true
        clip: true
        implicitHeight: root.open ? body.implicitHeight : 0
        visible: implicitHeight > 0

        Behavior on implicitHeight {
            NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
        }

        ColumnLayout {
            id: body
            width: parent.width
            spacing: 0
        }
    }
}
