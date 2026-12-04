// 󰂯 on, 󰂱 a device connected, 󰂲 off; hidden without an adapter.
// Click: bluetooth menu. Right click: blueman-manager.
import QtQuick
import Quickshell
import Quickshell.Bluetooth
import qs
import qs.services

BarText {
    id: root

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool connected: adapter ? adapter.devices.values.some(d => d.connected) : false

    visible: adapter !== null
    hmargin: 7
    text: !adapter?.enabled ? "󰂲" : connected ? "󰂱" : "󰂯"
    color: !adapter?.enabled ? Theme.outline : connected ? Theme.tertiary : Theme.primary
    onClicked: m => {
        if (m.button === Qt.RightButton)
            Cmd.detached(["blueman-manager"])
        else
            Menus.toggle("bluetooth", root)
    }
}
