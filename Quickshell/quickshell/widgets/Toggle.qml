// On/off switch glyph (Wi-Fi, Bluetooth, keep awake)
import QtQuick
import qs

Clickable {
    id: root

    property bool on: false

    hpad: 4
    vpad: 0
    hoverColor: "transparent"

    Txt {
        text: root.on ? "󰔡" : "󰨙"
        font.pixelSize: 26
        color: root.on ? Theme.primary : Theme.outline
    }
}
