// Volume of the default output (PipeWire). Hovering it slides out the microphone and a
// volume slider to its left.
//   volume: click audio menu, right click mute, scroll ±5%
//   microphone: click mute, right click the audio mixer (Config.audioMixer)
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Pipewire
import qs
import qs.widgets
import qs.services

RowLayout {
    id: root

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var source: Pipewire.defaultAudioSource
    readonly property bool muted: sink?.audio?.muted ?? true
    readonly property int volume: Math.round((sink?.audio?.volume ?? 0) * 100)
    readonly property bool headphones: /head|g[0-9]{3}/i.test(sink?.description ?? "")

    spacing: 0

    PwObjectTracker {
        objects: [root.sink, root.source]
    }

    function setVolume(v) {
        if (sink?.audio)
            sink.audio.volume = Math.max(0, Math.min(100, v)) / 100
    }

    HoverHandler {
        id: hover
    }

    // Drawer: microphone and slider
    Item {
        id: drawer
        Layout.preferredWidth: hover.hovered || slider.dragging ? drawerRow.implicitWidth : 0
        implicitHeight: 36
        clip: true

        Behavior on Layout.preferredWidth {
            NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
        }

        RowLayout {
            id: drawerRow
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 0

            BarText {
                text: root.source?.audio?.muted ? "\uf131" : "\udb80\udf6c"
                color: root.source?.audio?.muted ? Theme.outline : Theme.primary
                onClicked: m => {
                    if (m.button === Qt.RightButton)
                        Cmd.detached([Config.audioMixer])
                    else if (root.source?.audio)
                        root.source.audio.muted = !root.source.audio.muted
                }
            }
            Slider {
                id: slider
                Layout.fillWidth: false
                Layout.preferredWidth: 100
                from: 0
                to: 100
                value: root.volume
                muted: root.muted
                onMoved: v => root.setVolume(v)
            }
        }
    }

    BarText {
        id: volumeText
        text: root.muted ? "󰝟 0%"
            : (root.headphones ? "\uf025" : ["\uf026", "\uf027", "\uf028"][Math.min(2, Math.floor(root.volume / 34))])
              + " " + root.volume + "%"
        onClicked: m => {
            if (m.button === Qt.RightButton) {
                if (root.sink?.audio)
                    root.sink.audio.muted = !root.sink.audio.muted
            } else {
                Menus.toggle("audio", volumeText)
            }
        }
        onWheel: w => root.setVolume(root.volume + (w.angleDelta.y > 0 ? 5 : -5))
    }
}
