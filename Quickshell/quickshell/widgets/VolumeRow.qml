// Mute button, slider, percentage
import QtQuick
import QtQuick.Layouts
import qs

RowLayout {
    id: root

    property string icon
    property bool muted: false
    property real value: 0

    signal mute
    signal moved(real value)

    Layout.fillWidth: true
    spacing: 0

    Clickable {
        hpad: 4
        vpad: 2
        radius: 6
        onClicked: root.mute()

        Txt {
            Layout.preferredWidth: 26
            horizontalAlignment: Text.AlignHCenter
            text: root.icon
            font.pixelSize: 20
            color: root.muted ? Theme.error : Theme.primary
        }
    }

    Slider {
        id: slider
        from: 0
        to: 100
        value: root.value
        muted: root.muted
        onMoved: v => root.moved(v)
    }

    Txt {
        Layout.preferredWidth: 44
        horizontalAlignment: Text.AlignRight
        text: Math.round(slider.shown) + "%"
        color: Theme.dim
    }
}
