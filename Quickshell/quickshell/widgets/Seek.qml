// Position, seek bar and length under a player
import QtQuick
import QtQuick.Layouts
import qs

RowLayout {
    id: root

    property real pos: 0
    property real length: 0
    property string posText: "0:00"
    property string lengthText: "0:00"

    signal seek(real seconds)

    Layout.fillWidth: true
    Layout.topMargin: 10
    spacing: 0

    function fmt(s) {
        s = Math.max(0, Math.floor(s))
        const h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60), sec = s % 60
        const mm = h > 0 ? String(m).padStart(2, "0") : String(m)
        return (h > 0 ? h + ":" : "") + mm + ":" + String(sec).padStart(2, "0")
    }

    Txt {
        Layout.preferredWidth: 40
        text: slider.dragging ? root.fmt(slider.shown) : root.posText
        color: Theme.dim
        font.pixelSize: 11
        font.bold: false
    }
    Slider {
        id: slider
        implicitWidth: 0
        from: 0
        to: root.length > 0 ? root.length : 1
        value: root.pos
        onMoved: v => root.seek(v)
    }
    Txt {
        Layout.preferredWidth: 40
        horizontalAlignment: Text.AlignRight
        text: root.lengthText
        color: Theme.dim
        font.pixelSize: 11
        font.bold: false
    }
}
