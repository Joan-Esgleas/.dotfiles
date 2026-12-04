// YouTube Music menu (its card in the audio menu, or `qs ipc call menu toggle music`): now
// playing, search, most played, playlists and the queue. State from the scripts/ytm.py
// daemon (services/Ytm.qml); every button runs a ytm.py command.
import QtQuick
import QtQuick.Layouts
import qs
import qs.widgets
import qs.services

Frame {
    id: root

    readonly property var p: Ytm.player
    readonly property var l: Ytm.lists
    readonly property var view: l.view

    contentWidth: 480

    component TabButton: Clickable {
        id: tab

        property string name
        property string icon
        property string label
        readonly property bool current: root.l.tab === name || (name === "playlists" && root.l.tab === "playlist")

        Layout.fillWidth: true
        Layout.preferredWidth: 1
        hpad: 8
        vpad: 6
        gradientFill: current
        baseColor: Theme.card
        onClicked: Ytm.run(["tab", name])

        Item { Layout.fillWidth: true }
        Txt {
            text: tab.icon
            color: tab.current ? Theme.primaryFg : tab.hovered ? Theme.primary : Theme.dim
        }
        Txt {
            text: tab.label
            font.pixelSize: 12
            color: tab.current ? Theme.primaryFg : tab.hovered ? Theme.primary : Theme.dim
        }
        Item { Layout.fillWidth: true }
    }

    component SmallButton: IconButton {
        size: 16
        hpad: 6
        vpad: 4
    }

    // A song (search, most played, a playlist). Click: play now. Right click: its radio.
    component TrackRow: Clickable {
        id: track

        property var it

        Layout.fillWidth: true
        hpad: 8
        vpad: 6
        spacing: 10
        onClicked: b => Ytm.run([b === Qt.RightButton ? "radio" : "play", it.videoId])

        Cover {
            source: track.it.art
            glyph: ""
        }
        RowText {
            text: track.it.title
            sub: track.it.artist + (track.it.duration ? "  ·  " + track.it.duration : "")
                 + (track.it.plays && track.it.plays !== "0" ? "  ·  " + track.it.plays + "×" : "")
        }
        SmallButton {
            icon: "󰐑"
            onClicked: Ytm.run(["next-up", track.it.videoId])
        }
        SmallButton {
            icon: "󰐒"
            onClicked: Ytm.run(["add", track.it.videoId])
        }
    }

    component PlaylistRow: Clickable {
        id: pl

        property var it

        Layout.fillWidth: true
        hpad: 8
        vpad: 6
        spacing: 10
        onClicked: Ytm.run(["open", it.playlistId])

        Cover {
            source: pl.it.art
            glyph: ""
        }
        RowText {
            text: pl.it.title
            sub: pl.it.count ? pl.it.count + " songs" : ""
        }
        SmallButton {
            icon: "󰐊"
            onClicked: Ytm.run(["playlist-play", pl.it.playlistId])
        }
        SmallButton {
            icon: "󰒟"
            onClicked: Ytm.run(["playlist-play", pl.it.playlistId, "shuffle"])
        }
        SmallButton {
            icon: "󰐒"
            onClicked: Ytm.run(["playlist-add", pl.it.playlistId])
        }
    }

    Header {
        icon: ""
        title: "YouTube Music"
        sub: root.l.expired ? "Logged out" : root.l.auth ? "" : "Not logged in: search only"

        IconButton {
            icon: "󰑐"
            onClicked: Ytm.run(["refresh"])
        }
        IconButton {
            icon: "󰅖"
            onClicked: Menus.close()
        }
    }

    // Log in (a terminal explains how to copy the request headers and reads them)
    Clickable {
        id: loginButton
        Layout.fillWidth: true
        Layout.bottomMargin: 6
        visible: Ytm.needsLogin
        vpad: 8
        baseColor: Theme.card
        onClicked: {
            Ytm.login()
            Menus.close()
        }

        Txt {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: root.l.expired ? "󰍂  Log in to YouTube Music again" : "󰍂  Log in to YouTube Music"
            color: loginButton.hovered ? Theme.primary : Theme.dim
        }
    }

    // Now playing
    Card {
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Cover {
                source: root.p.art
                size: 72
                glyph: ""
                glyphSize: 30
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                Txt {
                    Layout.fillWidth: true
                    text: Ytm.hasSong ? root.p.title : root.p.online ? "Nothing playing" : "Starting…"
                }
                Txt {
                    Layout.fillWidth: true
                    text: root.p.error !== "" ? root.p.error : root.p.status === "loading" ? "Loading…" : root.p.artist
                    color: root.p.error !== "" ? Theme.error : Theme.dim
                    font.pixelSize: 12
                    font.bold: false
                }
                RowLayout {
                    Layout.leftMargin: -10
                    Layout.topMargin: 4
                    spacing: 2

                    MediaButton {
                        icon: "󰒮"
                        onClicked: Ytm.run(["prev"])
                    }
                    MediaButton {
                        main: true
                        icon: Ytm.playing ? "󰏤" : "󰐊"
                        onClicked: Ytm.run(["toggle"])
                    }
                    MediaButton {
                        icon: "󰒭"
                        onClicked: Ytm.run(["next"])
                    }
                    // Autoplay: similar songs follow the queue
                    MediaButton {
                        icon: "󰛤"
                        off: !root.p.autoplay
                        onClicked: Ytm.run(["autoplay"])
                    }
                }
            }
        }
        YtmSeek {}
    }

    SearchBox {
        Layout.topMargin: 10
        Layout.bottomMargin: 8
        implicitHeight: 42
        placeholder: "Search songs"
        onEdited: t => Ytm.run(["search"], t)
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.bottomMargin: 6
        spacing: 4

        TabButton { name: "queue"; icon: "󰲸"; label: "Queue" }
        TabButton { name: "top"; icon: "󰈸"; label: "Top" }
        TabButton { name: "playlists"; icon: "󰌳"; label: "Playlists" }
        TabButton {
            visible: root.l.has_results
            name: "search"
            icon: "󰍉"
            label: "Results"
        }
    }

    ScrollList {
        implicitHeight: 380

        // ---------- Queue
        RowLayout {
            Layout.fillWidth: true
            visible: root.l.tab === "queue" && root.l.queue.length > 0
            spacing: 0

            Section {
                Layout.fillWidth: true
                text: `UP NEXT · ${root.l.queue.length}`
            }
            Clickable {
                id: clearQueue
                hpad: 8
                vpad: 2
                radius: 6
                onClicked: Ytm.run(["q-clear"])

                Txt {
                    text: "Clear"
                    font.pixelSize: 12
                    color: clearQueue.hovered ? Theme.primary : Theme.dim
                }
            }
        }
        Empty {
            visible: root.l.tab === "queue" && root.l.queue.length === 0
            text: "The queue is empty. Search for a song or pick one from Top or Playlists."
        }
        Repeater {
            model: root.l.tab === "queue" ? root.l.queue : []

            Clickable {
                id: q

                required property var modelData

                Layout.fillWidth: true
                hpad: 8
                vpad: 6
                spacing: 10
                onClicked: Ytm.run(["q-jump", String(modelData.index)])

                Cover {
                    source: q.modelData.art
                    glyph: ""
                }
                RowText {
                    text: q.modelData.title
                    sub: q.modelData.artist + (q.modelData.duration ? "  ·  " + q.modelData.duration : "")
                }
                SmallButton {
                    icon: "󰁝"
                    onClicked: Ytm.run(["q-next", String(q.modelData.index)])
                }
                ForgetButton {
                    icon: "󰅖"
                    onClicked: Ytm.run(["q-remove", String(q.modelData.index)])
                }
            }
        }

        // ---------- Search results, most played, playlists, a playlist's songs
        RowLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: 4
            visible: root.l.tab === "playlist"
            spacing: 2

            IconButton {
                icon: "󰁍"
                onClicked: Ytm.run(["tab", "playlists"])
            }
            Txt {
                Layout.fillWidth: true
                text: root.view.title
                color: Theme.primary
            }
            IconButton {
                icon: "󰐊"
                onClicked: Ytm.run(["playlist-play", root.view.id])
            }
            IconButton {
                icon: "󰒟"
                onClicked: Ytm.run(["playlist-play", root.view.id, "shuffle"])
            }
            IconButton {
                icon: "󰐒"
                onClicked: Ytm.run(["playlist-add", root.view.id])
            }
        }
        Empty {
            visible: root.l.tab !== "queue" && root.view.loading && root.view.items.length === 0
            text: "Loading…"
        }
        Empty {
            visible: root.l.tab !== "queue" && root.view.error !== ""
            text: root.view.error
            color: Theme.error
        }
        Empty {
            visible: root.l.tab !== "queue" && !root.view.loading && root.view.error === "" && root.view.items.length === 0
            text: root.l.tab === "top"
                ? "Nothing yet: songs you play here are counted, and your YouTube Music history shows up once you log in."
                : "Nothing found"
        }
        Repeater {
            model: root.l.tab !== "queue" ? root.view.items : []

            Loader {
                required property var modelData

                Layout.fillWidth: true
                sourceComponent: modelData.kind === "section" ? sectionRow
                               : modelData.kind === "playlist" ? playlistRow : trackRow

                Component {
                    id: sectionRow
                    Section { text: modelData.text }
                }
                Component {
                    id: trackRow
                    TrackRow { it: modelData }
                }
                Component {
                    id: playlistRow
                    PlaylistRow { it: modelData }
                }
            }
        }
    }
}
