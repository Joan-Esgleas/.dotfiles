// Audio menu: output/input volume and device, what's playing (YouTube Music first, then
// every other MPRIS player) with the visualizer on top, and apps playing sound.
// State from scripts/audio.py (services/Audio.qml), YouTube Music from services/Ytm.qml.
import QtQuick
import QtQuick.Layouts
import qs
import qs.widgets
import qs.services

Frame {
    id: root

    readonly property var a: Audio.state
    readonly property var ytm: Ytm.player

    contentWidth: 420

    Header {
        icon: "󰕾"
        title: "Audio"
        sub: root.a.sink.desc

        IconButton {
            icon: "󰒓"
            onClicked: {
                Menus.close()
                Cmd.detached([Config.audioMixer])
            }
        }
    }

    Section { text: "OUTPUT" }
    VolumeRow {
        icon: root.a.sink.muted ? "󰝟" : root.a.sink.volume > 66 ? "󰕾" : root.a.sink.volume > 33 ? "󰖀" : "󰕿"
        muted: root.a.sink.muted
        value: root.a.sink.volume
        onMute: Audio.run(["sink-mute"])
        onMoved: v => Audio.run(["sink-volume", String(v)])
    }
    DeviceList {
        key: "audio-sinks"
        devices: root.a.sinks
        current: root.a.sink.desc
        cmd: "set-sink"
    }

    Section { text: "INPUT" }
    VolumeRow {
        icon: root.a.source.muted ? "󰍭" : "󰍬"
        muted: root.a.source.muted
        value: root.a.source.volume
        onMute: Audio.run(["source-mute"])
        onMoved: v => Audio.run(["source-volume", String(v)])
    }
    DeviceList {
        key: "audio-sources"
        devices: root.a.sources
        current: root.a.source.desc
        cmd: "set-source"
    }

    // Now playing. The bars sit on the card that's playing: YouTube Music's, else the first
    // player playing (audio.py marks it viz), else the first card.
    ColumnLayout {
        Layout.fillWidth: true
        Layout.topMargin: 6
        spacing: 0
        visible: root.a.players.length > 0 || Ytm.hasSong || root.ytm.online

        // Shown while the ytm.py daemon is up, even with nothing loaded (an idle card that
        // opens the music menu); the bars only go on it once there's a song
        ColumnLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: 4
            spacing: 0
            visible: Ytm.hasSong || root.ytm.online

            Visualizer {
                visible: Ytm.playing || (Ytm.hasSong && !root.a.playing_any)
            }
            YtmCard {}
        }

        Repeater {
            model: root.a.players

            ColumnLayout {
                required property var modelData

                Layout.fillWidth: true
                Layout.bottomMargin: 4
                spacing: 0

                Visualizer {
                    visible: !Ytm.playing && (modelData.viz || (!root.a.playing_any && !Ytm.hasSong && modelData.first))
                }
                MediaPlayer {
                    player: modelData
                }
            }
        }
    }

    // Apps playing sound (folded by default, remembers how you left it)
    Dropdown {
        key: "audio-apps"
        Layout.topMargin: 10
        visible: root.a.streams.length > 0
        title: "Applications"
        count: String(root.a.streams.length)

        Repeater {
            model: root.a.streams

            Card {
                required property var modelData

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    RowIcon {
                        text: modelData.icon
                        color: Theme.primary
                    }
                    Txt { text: modelData.app }
                    Txt {
                        Layout.fillWidth: true
                        text: modelData.title
                        color: Theme.dim
                        font.pixelSize: 12
                        font.bold: false
                    }
                }
                VolumeRow {
                    icon: modelData.muted ? "󰝟" : "󰕾"
                    muted: modelData.muted
                    value: modelData.volume
                    onMute: Audio.run(["stream-mute", String(modelData.index)])
                    onMoved: v => Audio.run(["stream-volume", String(modelData.index), String(v)])
                }
            }
        }
    }
}
