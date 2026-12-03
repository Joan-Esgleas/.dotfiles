// YouTube Music in the audio menu's now playing: like a player's card, plus a button that
// opens the music menu (audio.py leaves this mpv out of its players)
import QtQuick
import QtQuick.Layouts
import qs
import qs.widgets
import qs.services

Card {
    id: root

    readonly property var p: Ytm.player

    Layout.topMargin: 0

    RowLayout {
        Layout.fillWidth: true
        spacing: 12

        Cover {
            source: root.p.art
            size: 64
            glyph: ""
            glyphSize: 30
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            Txt {
                Layout.fillWidth: true
                text: Ytm.hasSong ? root.p.title : "Nothing playing"
            }
            Txt {
                Layout.fillWidth: true
                text: root.p.status === "loading" ? "Loading… · YouTube Music"
                    : root.p.artist !== "" ? `${root.p.artist} · YouTube Music` : "YouTube Music"
                color: Theme.dim
                font.pixelSize: 12
                font.bold: false
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 2

                MediaButton {
                    visible: Ytm.hasSong
                    icon: "󰒮"
                    onClicked: Ytm.run(["prev"])
                }
                MediaButton {
                    visible: Ytm.hasSong
                    main: true
                    icon: root.p.status === "paused" ? "󰐊" : "󰏤"
                    onClicked: Ytm.run(["toggle"])
                }
                MediaButton {
                    visible: Ytm.hasSong
                    icon: "󰒭"
                    onClicked: Ytm.run(["next"])
                }
                Item { Layout.fillWidth: true }
                IconButton {
                    icon: ""
                    onClicked: Menus.open("music")
                }
            }
        }
    }

    YtmSeek {
        visible: Ytm.hasSong && Ytm.player.dur > 0
    }
}
