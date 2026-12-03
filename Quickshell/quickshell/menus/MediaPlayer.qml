// A player's card (MPRIS, through scripts/audio.py): cover, title, artist, controls, seek bar
import QtQuick
import QtQuick.Layouts
import qs
import qs.widgets
import qs.services

Card {
    id: root

    property var player
    readonly property var pos: Audio.positions[player.name] ?? null

    Layout.topMargin: 0

    RowLayout {
        Layout.fillWidth: true
        spacing: 12

        Cover {
            source: root.player.art
            size: 64
            glyph: "󰎆"
            glyphSize: 28
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            Txt {
                Layout.fillWidth: true
                text: root.player.title
            }
            Txt {
                Layout.fillWidth: true
                text: root.player.artist !== "" ? `${root.player.artist} · ${root.player.label}` : root.player.label
                color: Theme.dim
                font.pixelSize: 12
                font.bold: false
            }
            RowLayout {
                spacing: 2

                MediaButton {
                    icon: "󰒮"
                    onClicked: Audio.run(["player", root.player.name, "previous"])
                }
                MediaButton {
                    main: true
                    icon: root.player.playing ? "󰏤" : "󰐊"
                    onClicked: Audio.run(["player", root.player.name, "play-pause"])
                }
                MediaButton {
                    icon: "󰒭"
                    onClicked: Audio.run(["player", root.player.name, "next"])
                }
            }
        }
    }

    // No length (a live stream): no bar
    Seek {
        visible: (root.pos?.len ?? 0) > 0
        pos: root.pos?.pos ?? 0
        length: root.pos?.len ?? 0
        posText: root.pos?.pos_str ?? "0:00"
        lengthText: root.pos?.len_str ?? "0:00"
        onSeek: s => Audio.run(["player-seek", root.player.name, String(s)])
    }
}
