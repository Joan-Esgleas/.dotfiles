// Notifications menu (the bell): dunst's history, newest first, do not disturb and clear.
// Click a notification to show it again (to click its action), 󰅖 removes it.
// State from scripts/notifications.py (dunstctl), read only while the menu is open. Opening it
// marks everything as read: the dots show what was new since the last time.
import QtQuick
import QtQuick.Layouts
import qs
import qs.widgets
import qs.services

Frame {
    id: root

    readonly property var n: listPoll.value ?? {
        "running": false, "dnd": false, "count": 0, "unread": 0, "more": 0, "items": []
    }
    property bool marked: false

    contentWidth: 400

    JsonPoll {
        id: listPoll
        command: [Config.script("notifications.py"), "list"]
        interval: 2000
        // Listed as unread one last time, then marked as read (the bell stops counting them)
        onLoaded: {
            if (!root.marked) {
                root.marked = true
                Notifs.run(["seen"])
            }
        }
    }

    function run(args) {
        Notifs.run(args, () => listPoll.refresh())
    }

    Header {
        icon: root.n.dnd ? "󰂛" : root.n.unread > 0 ? "󰂞" : "󰂚"
        title: "Notifications"
        sub: !root.n.running ? "dunst isn't running"
           : root.n.dnd ? "Do not disturb: popups are hidden"
           : root.n.count === 0 ? "No notifications"
           : root.n.count === 1 ? "1 notification" : `${root.n.count} notifications`

        IconButton {
            visible: root.n.running
            off: !root.n.dnd
            icon: root.n.dnd ? "󰂛" : "󰂠"
            onClicked: root.run(["dnd"])
        }
        IconButton {
            visible: root.n.count > 0
            icon: "󰎟"
            onClicked: root.run(["clear"])
        }
    }

    Empty {
        visible: root.n.running && root.n.count === 0
        text: "You're all caught up"
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.topMargin: 8
        visible: root.n.count > 0
        spacing: 4

        Repeater {
            model: root.n.items

            Clickable {
                id: item

                required property var modelData
                readonly property var it: modelData

                Layout.fillWidth: true
                hpad: 0
                vpad: 0
                baseColor: it.critical ? Theme.alpha(Theme.error, 0.18) : Theme.card
                onClicked: {
                    Menus.close()
                    Cmd.script("notifications.py", ["show", String(item.it.id)])
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 10
                    Layout.rightMargin: 6
                    Layout.topMargin: 8
                    Layout.bottomMargin: 8
                    spacing: 6

                    Cover {
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: 2
                        Layout.rightMargin: 4
                        visible: item.it.image !== ""
                        source: item.it.image
                        size: 32
                        radius: 6
                    }
                    RowIcon {
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: 2
                        visible: item.it.image === ""
                        text: item.it.icon
                        font.pixelSize: 20
                        color: item.it.critical ? Theme.error : Theme.primary
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 0

                            Txt {
                                Layout.fillWidth: true
                                text: item.it.app
                                color: Theme.dim
                                font.pixelSize: 11
                                font.bold: false
                            }
                            Txt {
                                text: item.it.age
                                color: Theme.dim
                                font.pixelSize: 11
                                font.bold: false
                            }
                            // Unread: a dot after the age
                            Txt {
                                visible: item.it.unread
                                Layout.leftMargin: 9
                                Layout.rightMargin: 2
                                text: "●"
                                color: Theme.primary
                                font.pixelSize: 9
                            }
                        }
                        Txt {
                            Layout.fillWidth: true
                            Layout.topMargin: 1
                            text: item.it.summary
                        }
                        Txt {
                            Layout.fillWidth: true
                            Layout.topMargin: 2
                            visible: item.it.body !== ""
                            text: item.it.body
                            color: Theme.dim
                            font.pixelSize: 12
                            font.bold: false
                            elide: Text.ElideNone
                            wrapMode: Text.WordWrap
                        }
                    }

                    ForgetButton {
                        Layout.alignment: Qt.AlignTop
                        icon: "󰅖"
                        onClicked: root.run(["rm", String(item.it.id)])
                    }
                }
            }
        }
    }

    Empty {
        visible: root.n.more > 0
        text: `+${root.n.more} older`
    }
}
