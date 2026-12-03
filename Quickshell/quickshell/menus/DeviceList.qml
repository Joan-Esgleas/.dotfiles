// Output or input device as a dropdown: the current one when folded; unfolded, every device.
// Picking one makes it the default and folds the list again.
import QtQuick
import QtQuick.Layouts
import qs
import qs.widgets
import qs.services

Dropdown {
    id: root

    property var devices: []
    property string current: ""
    property string cmd: "set-sink"     // or set-source

    function deviceIcon(desc) {
        if (/head|g[0-9]{3}/i.test(desc))
            return "󰋋"
        if (/hdmi|display/i.test(desc))
            return "󰍹"
        return cmd === "set-source" ? "󰍬" : "󰓃"
    }

    title: current
    icon: deviceIcon(current)
    count: devices.length > 1 ? String(devices.length) : ""

    Repeater {
        model: root.devices

        Clickable {
            required property var modelData

            Layout.fillWidth: true
            onClicked: {
                Audio.run([root.cmd, String(modelData.index)])
                Menus.setUnfolded(root.key, false)
            }

            RowIcon { text: root.deviceIcon(modelData.desc) }
            RowText {
                text: modelData.desc
                strong: modelData.default
                color: modelData.default ? Theme.primary : Theme.text
            }
            Txt {
                visible: modelData.default
                text: "󰄬"
                color: Theme.primary
                font.pixelSize: 16
            }
        }
    }
}
