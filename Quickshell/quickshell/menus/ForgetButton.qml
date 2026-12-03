// The trash/cross at the end of a row (forget a network or device, remove an item)
import QtQuick
import qs
import qs.widgets

Clickable {
    id: root

    property string icon: "󰆴"

    hpad: 6
    vpad: 4
    radius: 6
    hoverColor: Theme.alpha(Theme.error, 0.12)

    Txt {
        text: root.icon
        color: root.hovered ? Theme.error : Theme.outline
    }
}
