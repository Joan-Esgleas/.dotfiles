pragma Singleton
// Which menu is open (only one at a time) and what the menus remember between openings
// (folded/unfolded dropdowns).
import QtQuick
import Quickshell
import qs

Singleton {
    id: root

    readonly property var names: ["audio", "power", "network", "bluetooth", "notifications",
                                  "calendar", "music", "launcher"]

    // "" when none is open
    property string current: ""
    // Power menu: the wallpaper picker is unfolded
    property bool wallpaperOpen: false
    // Dropdowns unfolded, by key (see widgets/Dropdown.qml)
    property var unfolded: ({})

    // While it exists the audio menu is open: scripts/cava.py runs cava for the visualizer
    // and scripts/audio.py positions updates the seek bars
    readonly property string audioFlag: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/qs-audio-open"

    function open(name, wallpaper) {
        if (names.indexOf(name) < 0)
            return
        wallpaperOpen = wallpaper === true
        current = name
    }

    function toggle(name) {
        if (current === name)
            close()
        else
            open(name)
    }

    function close() {
        current = ""
    }

    function isUnfolded(key) {
        return unfolded[key] === true
    }

    function setUnfolded(key, value) {
        const u = Object.assign({}, unfolded)
        u[key] = value
        unfolded = u
    }

    onCurrentChanged: {
        if (current === "audio")
            Cmd.run(["touch", audioFlag])
        else
            Cmd.run(["rm", "-f", audioFlag])
    }

    Component.onCompleted: Cmd.run(["rm", "-f", audioFlag])
}
