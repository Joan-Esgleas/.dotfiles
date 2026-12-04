// Bluetooth menu: adapter on/off, scan, connect/disconnect/pair/forget devices.
// State from scripts/bluetooth.py (bluetoothctl), read only while the menu is open.
import QtQuick
import QtQuick.Layouts
import qs
import qs.widgets
import qs.services

Frame {
    id: root

    readonly property var bt: btPoll.value ?? {
        "available": false, "powered": false, "scanning": false, "devices": [], "connected": 0,
        "busy": "", "has_manager": false
    }

    contentWidth: 380

    JsonPoll {
        id: btPoll
        command: [Config.script("bluetooth.py"), "status"]
        interval: 2000
    }

    function run(args) {
        Cmd.script("bluetooth.py", args, () => btPoll.refresh())
    }

    Header {
        icon: !root.bt.powered ? "󰂲" : root.bt.connected > 0 ? "󰂱" : "󰂯"
        title: "Bluetooth"
        sub: !root.bt.available ? "No adapter" : !root.bt.powered ? "Off" : root.bt.scanning ? "Scanning…" : "On"

        IconButton {
            visible: root.bt.powered
            off: !root.bt.scanning
            icon: root.bt.scanning ? "󰜺" : "󰑐"
            onClicked: root.run(["scan"])
        }
        Toggle {
            visible: root.bt.available
            on: root.bt.powered
            onClicked: root.run(["power"])
        }
        IconButton {
            visible: root.bt.has_manager
            icon: "󰒓"
            onClicked: {
                Cmd.script("bluetooth.py", ["settings"])
                Menus.close()
            }
        }
    }

    Section { text: "DEVICES" }
    Empty {
        visible: !root.bt.available
        text: "No Bluetooth adapter found"
    }
    Empty {
        visible: root.bt.available && !root.bt.powered
        text: "Bluetooth is off"
    }
    Empty {
        visible: root.bt.powered && root.bt.devices.length === 0
        text: root.bt.scanning ? "Looking for devices…" : "No devices yet: press 󰑐 to scan"
    }

    Repeater {
        model: root.bt.powered ? root.bt.devices : []

        RowLayout {
            id: dev

            required property var modelData
            readonly property var d: modelData
            readonly property bool busy: root.bt.busy === d.mac

            Layout.fillWidth: true
            spacing: 0

            Clickable {
                Layout.fillWidth: true
                active: dev.d.connected
                baseColor: dev.busy ? Theme.alpha(Theme.tertiary, 0.15) : "transparent"
                onClicked: root.run(["toggle", dev.d.mac])

                RowIcon { text: dev.d.icon }
                RowText {
                    text: dev.d.name
                    strong: dev.d.connected
                    sub: dev.busy ? "Working…"
                       : dev.d.connected ? "Connected" + (dev.d.battery !== "" ? ` · 󰁹 ${dev.d.battery}%` : "")
                       : dev.d.paired ? "Paired" : "New device"
                }
                Txt {
                    visible: dev.d.connected
                    text: "󰄬"
                    color: Theme.primary
                    font.pixelSize: 16
                }
            }
            ForgetButton {
                visible: dev.d.paired
                onClicked: root.run(["remove", dev.d.mac])
            }
        }
    }
}
