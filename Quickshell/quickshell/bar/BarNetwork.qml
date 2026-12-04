// Wi-Fi signal, cable, or offline (NetworkManager). Click: network menu.
// Right click: nm-connection-editor.
import QtQuick
import Quickshell
import Quickshell.Networking
import qs
import qs.services

BarText {
    id: root

    readonly property var devices: Networking.devices.values
    readonly property var wifi: {
        for (let i = 0; i < devices.length; i++) {
            const d = devices[i]
            if (d.type !== DeviceType.Wifi || !d.connected)
                continue
            const nets = d.networks.values
            for (let j = 0; j < nets.length; j++)
                if (nets[j].connected)
                    return nets[j]
        }
        return null
    }
    readonly property bool wired: devices.some(d => d.type === DeviceType.Wired && d.connected)
    // 0-1 (some versions report 0-100)
    readonly property real signal: wifi ? (wifi.signalStrength > 1 ? wifi.signalStrength / 100 : wifi.signalStrength) : 0

    // A cable wins over Wi-Fi (it's the default route when both are up, like in Waybar)
    text: wired ? "󰈀"
        : wifi ? ["󰤟", "󰤢", "󰤥", "󰤨"][Math.max(0, Math.min(3, Math.floor(signal * 4)))]
        : "󰖪"
    color: wifi || wired ? Theme.primary : Theme.outline
    onClicked: m => {
        if (m.button === Qt.RightButton)
            Cmd.detached(["nm-connection-editor"])
        else
            Menus.toggle("network", root)
    }
}
