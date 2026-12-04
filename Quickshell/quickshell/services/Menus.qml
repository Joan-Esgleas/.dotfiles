pragma Singleton
// Which menu is open (only one at a time) and what the menus remember between openings
// (folded/unfolded dropdowns).
import QtQuick
import Quickshell
import qs

Singleton {
    id: root

    readonly property var names: ["audio", "power", "network", "bluetooth", "notifications",
                                  "calendar", "music", "launcher", "tray"]

    // "" when none is open
    property string current: ""
    // close() was called: the menu goes at the next turn of the event loop
    property bool closing: false
    // Screen x of the middle of the bar item that opened the menu (its window points at it
    // with a small triangle), -1 when it wasn't opened from the bar
    property real openerX: -1
    // The tray app whose menu is open (the "tray" menu)
    property var trayItem: null
    // The bar's distance from the screen's left side (Bar.qml sets it)
    property real barLeft: 0
    // Power menu: the wallpaper picker is unfolded
    property bool wallpaperOpen: false
    // Dropdowns unfolded, by key (see widgets/Dropdown.qml)
    property var unfolded: ({})

    // While it exists the audio menu is open: scripts/cava.py runs cava for the visualizer
    // and scripts/audio.py positions updates the seek bars
    readonly property string audioFlag: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/qs-audio-open"

    // opener: the bar item clicked (optional)
    function open(name, wallpaper, opener) {
        if (names.indexOf(name) < 0)
            return
        wallpaperOpen = wallpaper === true
        openerX = opener ? opener.mapToItem(null, opener.width / 2, 0).x + barLeft : -1
        closing = false
        current = name
    }

    function toggle(name, opener) {
        if (current === name && !closing)
            close()
        else
            open(name, false, opener)
    }

    // A tray app's menu (bar/Tray.qml); again on the same app closes it
    function openTray(item, opener) {
        if (current === "tray" && trayItem === item && !closing) {
            close()
            return
        }
        trayItem = item
        open("tray", false, opener)
    }

    // Not right away: menus call it from their own buttons (Menus.close(), then run something),
    // and closing destroys the menu, the button and the code still running in it (Quickshell
    // crashed: notifications, launcher, power...). open() before then cancels it.
    function close() {
        closing = true
        Qt.callLater(root.finishClose)
    }

    function finishClose() {
        if (closing) {
            closing = false
            current = ""
        }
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
