// Battery, like Waybar's battery module: an icon per 9% of charge (󰂎 empty .. 󰁹 full),
// 󰂄 while charging or plugged in. Green; yellow charging/plugged; red at 20% or less on battery.
// From UPower; hidden without a laptop battery (desktop PCs).
import QtQuick
import Quickshell.Services.UPower
import qs

BarText {
    id: root

    readonly property var battery: UPower.displayDevice
    readonly property int capacity: Math.round((battery?.percentage ?? 0) * 100)
    readonly property bool charging: battery?.state === UPowerDeviceState.Charging
    // On AC power and not charging (full, or held below full)
    readonly property bool plugged: !UPower.onBattery
    readonly property var icons: ["󰂎", "󰁺", "󰁻", "󰁼", "󰁽", "󰁾", "󰁿", "󰂀", "󰂁", "󰂂", "󰁹"]

    visible: (battery?.isLaptopBattery ?? false) && battery.isPresent
    cursorShape: Qt.ArrowCursor
    // Waybar: capacity / (100 / number of icons), with integer division
    text: charging || plugged ? "󰂄" : icons[Math.min(icons.length - 1, Math.floor(capacity / Math.floor(100 / icons.length)))]
    color: charging || plugged ? "#edd08c" : capacity <= 20 ? "red" : "#a6d189"
}
