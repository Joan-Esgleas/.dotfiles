// Network menu: live internet speed, details of the active connections, Wi-Fi on/off,
// networks to join (with password), other wired connections.
// State from scripts/network.py (nmcli), read only while the menu is open.
import QtQuick
import QtQuick.Layouts
import qs
import qs.widgets
import qs.services

Frame {
    id: root

    readonly property var net: netPoll.value ?? {
        "online": false, "wifi_device": "", "wifi_on": false, "wifi_active": "", "networks": [],
        "wired": [], "details": [], "wired_down": [], "busy": "", "has_editor": false
    }
    readonly property var speed: speedPoll.value ?? { "iface": "", "down": "--", "up": "--", "down_mbps": 0, "up_mbps": 0 }
    property var history: []           // download speed, one sample a second (last minute)
    property string passFor: ""        // BSSID of the network whose password is being typed

    contentWidth: 400

    JsonPoll {
        id: netPoll
        command: [Config.script("network.py"), "status"]
        interval: 3000
    }
    JsonPoll {
        id: speedPoll
        command: [Config.script("network.py"), "speed"]
        interval: 1000
        onLoaded: {
            const h = root.history.concat([value.down_mbps ?? 0])
            root.history = h.slice(-60)
        }
    }

    // Run a network.py command, then read the state again
    function run(args, input) {
        Cmd.script("network.py", args, () => netPoll.refresh(), input)
    }

    Header {
        icon: root.net.wifi_active !== "" ? "󰖩" : root.net.online ? "󰈀" : "󰖪"
        title: "Network"
        sub: root.net.wifi_active !== "" ? root.net.wifi_active : root.net.online ? "Wired" : "Offline"

        IconButton {
            visible: root.net.wifi_device !== "" && root.net.wifi_on
            icon: "󰑐"
            onClicked: root.run(["rescan"])
        }
        Toggle {
            visible: root.net.wifi_device !== ""
            on: root.net.wifi_on
            onClicked: root.run(["wifi-toggle"])
        }
    }

    // Live speed: download and upload, and the download of the last minute as a graph
    Card {
        Layout.topMargin: 4
        Layout.bottomMargin: 8
        visible: root.speed.iface !== ""

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Repeater {
                model: [
                    { "icon": "󰇚", "label": "Download", "value": root.speed.down, "color": Theme.primary },
                    { "icon": "󰕒", "label": "Upload", "value": root.speed.up, "color": Theme.tertiary }
                ]

                RowLayout {
                    required property var modelData

                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    spacing: 6

                    Txt {
                        Layout.preferredWidth: 26
                        text: modelData.icon
                        font.pixelSize: 22
                        color: modelData.color
                    }
                    ColumnLayout {
                        spacing: 0

                        Txt {
                            text: modelData.label
                            color: Theme.dim
                            font.pixelSize: 11
                            font.bold: false
                        }
                        Txt {
                            text: modelData.value
                            font.pixelSize: 15
                        }
                    }
                }
            }
        }

        Canvas {
            id: graph

            Layout.fillWidth: true
            Layout.topMargin: 8
            implicitHeight: 36

            property var points: root.history
            onPointsChanged: requestPaint()
            onWidthChanged: requestPaint()

            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                const pts = points
                if (pts.length < 2)
                    return
                const max = Math.max(1, ...pts)
                const step = width / 59
                const x0 = width - (pts.length - 1) * step
                const y = v => height - 2 - (v / max) * (height - 4)
                ctx.beginPath()
                ctx.moveTo(x0, height)
                for (let i = 0; i < pts.length; i++)
                    ctx.lineTo(x0 + i * step, y(pts[i]))
                ctx.lineTo(width, height)
                ctx.closePath()
                ctx.fillStyle = Theme.alpha(Theme.primary, 0.18)
                ctx.fill()
                ctx.beginPath()
                for (let i = 0; i < pts.length; i++)
                    ctx.lineTo(x0 + i * step, y(pts[i]))
                ctx.lineWidth = 2
                ctx.lineJoin = "round"
                ctx.lineCap = "round"
                ctx.strokeStyle = Theme.primary
                ctx.stroke()
            }
        }
    }

    // Active connections and their details (what Waybar's tooltip showed)
    Dropdown {
        key: "net-conn"
        Layout.topMargin: 10
        visible: root.net.details.length > 0
        title: "Active connections"
        count: String(root.net.details.length)

        Repeater {
            model: root.net.details

            Card {
                id: detail

                required property var modelData

                RowLayout {
                    Layout.fillWidth: true
                    Layout.bottomMargin: 6
                    spacing: 6

                    RowIcon {
                        text: detail.modelData.icon
                        color: Theme.primary
                    }
                    Txt {
                        Layout.fillWidth: true
                        text: detail.modelData.title
                    }
                }
                Repeater {
                    model: detail.modelData.rows

                    RowLayout {
                        required property var modelData

                        Layout.fillWidth: true
                        Layout.leftMargin: 2
                        Layout.rightMargin: 2
                        spacing: 6

                        Txt {
                            Layout.preferredWidth: 90
                            text: modelData.k
                            color: Theme.dim
                            font.pixelSize: 12
                            font.bold: false
                        }
                        Txt {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignRight
                            text: modelData.v
                            font.pixelSize: 12
                        }
                    }
                }
            }
        }
    }

    Empty {
        visible: root.net.wifi_device === ""
        text: "No Wi-Fi adapter"
    }
    Empty {
        visible: root.net.wifi_device !== "" && !root.net.wifi_on
        text: "Wi-Fi is off"
    }
    Empty {
        visible: root.net.wifi_device !== "" && root.net.wifi_on && root.net.networks.length === 0
        text: "Looking for networks…"
    }

    // Networks to join, with the password field under the list
    Dropdown {
        key: "net-wifi"
        Layout.topMargin: 10
        visible: root.net.networks.length > 0
        title: "Wi-Fi"
        count: String(root.net.networks.length)

        Repeater {
            model: root.net.networks

            RowLayout {
                id: wifiRow

                required property var modelData
                readonly property var n: modelData
                readonly property bool busy: root.net.busy === n.bssid

                Layout.fillWidth: true
                spacing: 0

                Clickable {
                    Layout.fillWidth: true
                    active: wifiRow.n.active
                    baseColor: wifiRow.busy ? Theme.alpha(Theme.tertiary, 0.15) : "transparent"
                    onClicked: {
                        if (wifiRow.n.active)
                            root.run(["disconnect", root.net.wifi_device])
                        else if (wifiRow.n.needs_password)
                            root.passFor = root.passFor === wifiRow.n.bssid ? "" : wifiRow.n.bssid
                        else
                            root.run(["connect", wifiRow.n.bssid])
                    }

                    RowIcon { text: wifiRow.n.icon }
                    RowText {
                        text: wifiRow.n.ssid
                        strong: wifiRow.n.active
                        sub: wifiRow.busy ? "Connecting…" : wifiRow.n.active ? "Connected"
                           : wifiRow.n.known ? "Saved" : ""
                    }
                    Txt {
                        visible: wifiRow.n.secure
                        text: "󰌾"
                        color: Theme.dim
                        font.pixelSize: 12
                        font.bold: false
                    }
                    Txt {
                        visible: wifiRow.n.active
                        text: "󰄬"
                        color: Theme.primary
                        font.pixelSize: 16
                    }
                }
                ForgetButton {
                    visible: wifiRow.n.known
                    onClicked: root.run(["forget", wifiRow.n.bssid])
                }
            }
        }

        // Outside the rows: they're rebuilt every 3 s, which would empty a field inside one
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.passFor !== ""
            spacing: 0

            Txt {
                Layout.fillWidth: true
                Layout.topMargin: 2
                Layout.leftMargin: 36
                text: {
                    const n = root.net.networks.find(n => n.bssid === root.passFor)
                    return `Password for ${n ? n.ssid : "the network"} (Enter to connect)`
                }
                color: Theme.dim
                font.pixelSize: 11
                font.bold: false
            }
            TextField {
                id: password
                Layout.leftMargin: 36
                Layout.topMargin: 4
                Layout.bottomMargin: 6
                password: true
                onAccepted: t => {
                    const bssid = root.passFor
                    root.passFor = ""
                    password.text = ""
                    root.run(["connect-pass", bssid], t)
                }
            }
        }
    }

    // Cables not in use (Docker's veth among them); connected ones are under Active connections
    Dropdown {
        key: "net-eth"
        Layout.topMargin: 10
        visible: root.net.wired_down.length > 0
        title: "Ethernet"
        count: String(root.net.wired_down.length)

        Repeater {
            model: root.net.wired_down

            Clickable {
                required property var modelData

                Layout.fillWidth: true
                active: modelData.connected
                interactive: false

                RowIcon { text: modelData.connected ? "󰈀" : "󰈂" }
                RowText {
                    text: modelData.connected ? modelData.connection : "Disconnected"
                    sub: modelData.device + (modelData.ip !== "" ? " · " + modelData.ip : "")
                }
                Txt {
                    visible: modelData.connected
                    text: "󰄬"
                    color: Theme.primary
                    font.pixelSize: 16
                }
            }
        }
    }

    FooterButton {
        text: root.net.has_editor ? "󰒓  Network settings" : "󰒓  Network settings (nmtui)"
        onClicked: {
            Menus.close()
            Cmd.script("network.py", ["settings"])
        }
    }

    onPassForChanged: if (passFor !== "") password.input.forceActiveFocus()
}
