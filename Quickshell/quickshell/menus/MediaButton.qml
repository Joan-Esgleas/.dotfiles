// Previous / play-pause / next
import QtQuick
import qs
import qs.widgets

IconButton {
    property bool main: false

    hpad: 10
    vpad: 2
    size: main ? 22 : 18
}
