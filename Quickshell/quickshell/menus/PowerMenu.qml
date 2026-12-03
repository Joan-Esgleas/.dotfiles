// Power menu: lock, log out, reload Hyprland/Sway, reboot, shut down; system info (CPU/GPU
// temperature and load, RAM, disk); keep awake (idle inhibitor); screen brightness; power
// profiles; and a wallpaper picker (~/.config/Wallpapers).
// Log out, reboot and shut down ask for a second click.
import QtQuick
import QtQuick.Layouts
import qs
import qs.widgets
import qs.services

Frame {
    id: root

    property string confirm: ""        // action waiting for its second click
    property bool idle: idlePoll.value === true

    readonly property var info: infoPoll.value ?? { "title": "", "uptime": "" }
    readonly property var profiles: profilesPoll.value ?? { "current": "" }
    readonly property var sys: sysPoll.value ?? {
        "cpu": { "temp": null, "load": 0 }, "gpu": { "temp": null, "load": 0, "vram": "" },
        "ram": { "perc": 0, "text": "" }, "disk": { "perc": 0, "text": "" }
    }
    readonly property var bright: brightPoll.value ?? {
        "screens": [], "loading": true, "laptop": false, "has_ddcutil": false, "has_i2c": false
    }
    readonly property var walls: wallPoll.value ?? { "current": "", "rows": [], "count": 0 }

    contentWidth: 460

    JsonPoll {
        id: infoPoll
        command: [Config.script("power.sh"), "info"]
        interval: 60000
    }
    JsonPoll {
        id: profilesPoll
        command: [Config.script("power.sh"), "profiles"]
        interval: 3000
    }
    JsonPoll {
        id: idlePoll
        command: [Config.script("power.sh"), "idle"]
        interval: 2000
        onLoaded: root.idle = value === true
    }
    JsonPoll {
        id: sysPoll
        command: [Config.script("sysinfo.py")]
        interval: 2000
    }
    JsonPoll {
        id: brightPoll
        command: [Config.script("brightness.py"), "list"]
        interval: 3000
    }
    JsonPoll {
        id: wallPoll
        command: [Config.script("wallpapers.py"), "list"]
        interval: Menus.wallpaperOpen ? 3000 : 0
    }

    function act(action) {
        Menus.close()
        Cmd.script("power.sh", [action])
    }

    component PowerButton: Clickable {
        id: btn

        property string action
        property string icon
        property string label
        property bool needsConfirm: false
        property bool danger: false
        readonly property bool armed: root.confirm === action

        Layout.fillWidth: true
        Layout.preferredWidth: 1
        hpad: 6
        vpad: 11
        radius: 10
        baseColor: armed ? Theme.alpha(Theme.error, 0.22) : Theme.card
        hoverColor: armed ? Theme.alpha(Theme.error, 0.22) : Theme.hover
        onClicked: {
            if (needsConfirm && !armed)
                root.confirm = action
            else
                root.act(action)
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4

            Txt {
                Layout.alignment: Qt.AlignHCenter
                text: btn.icon
                font.pixelSize: 26
                color: btn.armed || btn.danger ? Theme.error : btn.hovered ? Theme.primary : Theme.surfaceFg
            }
            Txt {
                Layout.alignment: Qt.AlignHCenter
                text: btn.armed ? "Sure?" : btn.label
                font.pixelSize: 11
                color: btn.armed ? Theme.error : Theme.dim
            }
        }
    }

    // A tile of the SYSTEM grid: big value, a detail line and a bar (load or fill)
    component StatTile: Card {
        id: tile

        property string icon
        property string name
        property string value
        property string sub
        property real perc: 0
        property string level: ""      // "", "warn" or "hot"

        Layout.preferredWidth: 1
        Layout.topMargin: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            RowIcon {
                text: tile.icon
                color: tile.level === "hot" ? Theme.error : Theme.primary
            }
            Txt {
                Layout.fillWidth: true
                text: tile.name
                font.pixelSize: 13
            }
            Txt {
                text: tile.value
                font.pixelSize: 15
                color: tile.level === "hot" ? Theme.error : tile.level === "warn" ? Theme.tertiary : Theme.primary
            }
        }
        Txt {
            Layout.fillWidth: true
            text: tile.sub
            color: Theme.dim
            font.pixelSize: 11
            font.bold: false
        }
        StatBar {
            value: tile.perc
            level: tile.level
        }
    }

    // 85°C+ hot, 70°C+ warm
    component TempTile: StatTile {
        property var temp: null
        property real load: 0
        property string extra: ""
        readonly property bool known: temp !== null && temp !== undefined && temp !== ""

        value: known ? `${temp}°C` : "--"
        sub: `${load}% load` + (extra !== "" ? ` · ${extra}` : "")
        perc: load
        level: known && temp >= 85 ? "hot" : known && temp >= 70 ? "warn" : ""
    }

    component ProfileButton: Clickable {
        id: prof

        property string profile
        property string icon
        property string label
        readonly property bool current: root.profiles.current === profile

        visible: root.profiles[profile] === true
        Layout.fillWidth: true
        gradientFill: current
        baseColor: Theme.card
        onClicked: Cmd.script("power.sh", ["profile", profile], () => profilesPoll.refresh())

        Item { Layout.fillWidth: true }
        Txt {
            text: prof.icon
            font.pixelSize: 16
            color: prof.current ? Theme.primaryFg : Theme.text
        }
        Txt {
            text: prof.label
            font.pixelSize: 12
            color: prof.current ? Theme.primaryFg : Theme.text
        }
        Item { Layout.fillWidth: true }
    }

    Header {
        icon: "󰀄"
        title: root.info.title
        sub: root.info.uptime
    }

    Section { text: "SESSION" }
    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        PowerButton { action: "lock"; icon: "󰌾"; label: "Lock" }
        PowerButton { action: "logout"; icon: "󰍃"; label: "Log out"; needsConfirm: true }
        PowerButton { action: "reload"; icon: "󰑓"; label: "Reload" }
        PowerButton { action: "reboot"; icon: "󰜉"; label: "Reboot"; needsConfirm: true }
        PowerButton { action: "shutdown"; icon: "⏻"; label: "Power off"; needsConfirm: true; danger: true }
    }

    Section { text: "SYSTEM" }
    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        TempTile {
            Layout.topMargin: 0
            icon: "󰻠"
            name: "CPU"
            temp: root.sys.cpu.temp
            load: root.sys.cpu.load
        }
        TempTile {
            Layout.topMargin: 0
            icon: "󰢮"
            name: "GPU"
            temp: root.sys.gpu.temp
            load: root.sys.gpu.load
            extra: root.sys.gpu.vram ?? ""
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        StatTile {
            icon: "󰍛"
            name: "RAM"
            value: `${root.sys.ram.perc}%`
            sub: root.sys.ram.text
            perc: root.sys.ram.perc
            level: root.sys.ram.perc >= 90 ? "hot" : root.sys.ram.perc >= 75 ? "warn" : ""
        }
        StatTile {
            icon: "󰋊"
            name: "Disk"
            value: `${root.sys.disk.perc}%`
            sub: root.sys.disk.text
            perc: root.sys.disk.perc
            level: root.sys.disk.perc >= 90 ? "hot" : root.sys.disk.perc >= 75 ? "warn" : ""
        }
    }

    Section { text: "IDLE" }
    Clickable {
        Layout.fillWidth: true
        active: root.idle
        onClicked: {
            root.idle = !root.idle
            Cmd.script("power.sh", ["idle-toggle"], () => idlePoll.refresh())
        }

        RowIcon {
            text: root.idle ? "󰅶" : "󰾪"
            color: root.idle ? Theme.primary : Theme.dim
        }
        RowText {
            text: "Keep awake"
            strong: root.idle
            sub: root.idle ? "No auto-lock, screen off or suspend"
                           : "Locks after 10 min, screen off at 11, suspend at 30"
        }
        Txt {
            text: root.idle ? "󰔡" : "󰨙"
            font.pixelSize: 26
            color: root.idle ? Theme.primary : Theme.outline
        }
    }

    // Screen brightness (a slider per screen), then the power profiles
    Section { text: "POWER" }
    Dropdown {
        key: "brightness"
        icon: "󰃠"
        title: "Brightness"
        value: root.bright.screens.length > 0 ? `${root.bright.screens[0].value}%` : ""
        count: root.bright.screens.length > 1 ? String(root.bright.screens.length) : ""

        Repeater {
            model: root.bright.screens

            Card {
                required property var modelData

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    RowIcon {
                        text: modelData.kind === "backlight" ? "󰃠" : "󰍹"
                        color: Theme.primary
                    }
                    Txt {
                        Layout.fillWidth: true
                        text: modelData.name
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    Txt {
                        Layout.preferredWidth: 30
                        horizontalAlignment: Text.AlignHCenter
                        text: brightSlider.shown > 66 ? "󰃠" : brightSlider.shown > 33 ? "󰃟" : "󰃞"
                        font.pixelSize: 20
                        color: Theme.primary
                    }
                    Slider {
                        id: brightSlider
                        from: 1
                        to: 100
                        value: modelData.value
                        onMoved: v => Cmd.script("brightness.py", ["set", modelData.id, String(v)])
                    }
                    Txt {
                        Layout.preferredWidth: 44
                        horizontalAlignment: Text.AlignRight
                        text: `${Math.round(brightSlider.shown)}%`
                        color: Theme.dim
                    }
                }
            }
        }
        Empty {
            visible: root.bright.screens.length === 0
            text: root.bright.loading ? "Looking for screens…"
                : !root.bright.has_ddcutil ? "Install ddcutil to change the brightness of your monitors"
                : !root.bright.has_i2c ? "Load the i2c-dev module to change the brightness of your monitors (setup.sh)"
                : "No screen with brightness control (turn on DDC/CI in the monitor's menu)"
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: 6
        spacing: 8
        visible: root.profiles["power-saver"] === true || root.profiles.balanced === true
                 || root.profiles.performance === true

        ProfileButton { profile: "power-saver"; icon: "󰌪"; label: "Saver" }
        ProfileButton { profile: "balanced"; icon: "󰗑"; label: "Balanced" }
        ProfileButton { profile: "performance"; icon: "󰓅"; label: "Performance" }
    }

    // Wallpaper picker: changing it recolors everything (hypr|sway/scripts/wallpaper.sh)
    Section { text: "APPEARANCE" }
    Clickable {
        Layout.fillWidth: true
        active: Menus.wallpaperOpen
        onClicked: Menus.wallpaperOpen = !Menus.wallpaperOpen

        RowIcon {
            text: "󰸉"
            color: Menus.wallpaperOpen ? Theme.primary : Theme.dim
        }
        RowText {
            text: "Wallpaper"
            strong: Menus.wallpaperOpen
            sub: root.walls.current !== "" ? root.walls.current : "Change the wallpaper and colors"
        }
        Txt {
            text: Menus.wallpaperOpen ? "󰅀" : "󰅂"
            color: Theme.primary
            font.pixelSize: 16
        }
    }
    Item {
        Layout.fillWidth: true
        clip: true
        implicitHeight: Menus.wallpaperOpen ? wallGrid.implicitHeight + 8 : 0
        visible: implicitHeight > 0

        Behavior on implicitHeight {
            NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
        }

        Empty {
            visible: root.walls.count === 0
            y: 8
            width: parent.width
            text: "No images in ~/.config/Wallpapers"
        }

        GridLayout {
            id: wallGrid
            y: 8
            width: parent.width
            columns: 3
            columnSpacing: 8
            rowSpacing: 8

            Repeater {
                model: [].concat(...Array.from(root.walls.rows, r => Array.from(r))).filter(w => w.index >= 0)

                Rectangle {
                    id: wall

                    required property var modelData

                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: 90
                    radius: 10
                    color: wallMouse.containsMouse && !modelData.current ? Theme.alpha(Theme.primary, 0.5) : "transparent"

                    GradientShape {
                        anchors.fill: parent
                        radius: 10
                        visible: wall.modelData.current
                    }

                    Cover {
                        anchors.fill: parent
                        anchors.margins: 3
                        size: 0
                        radius: 7
                        source: wall.modelData.thumb
                        glyph: "󰸉"
                        glyphSize: 22
                    }

                    MouseArea {
                        id: wallMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (!wall.modelData.current)
                                Cmd.script("wallpapers.py", ["set", String(wall.modelData.index)],
                                           () => wallPoll.refresh())
                        }
                    }
                }
            }
        }
    }
}
