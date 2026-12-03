// The window the menus open in: it covers the bar's screen below the bar (so clicking another
// bar item switches menus), is see-through, and closes the menu on a click anywhere outside
// it or on Escape. It takes the keyboard while it's open (search and password fields).
// launcher: this one shows the app launcher only, centered; it has its own layer namespace
// (quickshell-launcher) so Hyprland blurs behind it (hyprland.lua).
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.services

PanelWindow {
    id: win

    property bool launcher: false
    readonly property string menu: launcher ? (Menus.current === "launcher" ? "launcher" : "")
                                            : (Menus.current === "launcher" ? "" : Menus.current)

    screen: Config.barScreen
    visible: menu !== ""
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    exclusionMode: ExclusionMode.Normal
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: launcher ? "quickshell-launcher" : "quickshell-menu"
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    // Outside the menu: close it
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: Menus.close()
    }

    FocusScope {
        id: box

        focus: true
        width: loader.implicitWidth
        height: loader.implicitHeight
        // Calendar and launcher centered, the rest at the right, 8px under the bar
        x: win.menu === "launcher" || win.menu === "calendar" ? Math.round((win.width - width) / 2)
                                                              : win.width - width - 10
        y: win.menu === "launcher" ? Math.max(8, Math.round((win.height - height) / 2) - 80) : 8

        Keys.onEscapePressed: Menus.close()

        // Clicks inside the menu that no button takes stop here instead of closing it
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        }

        Loader {
            id: loader
            focus: true
            active: win.menu !== ""
            sourceComponent: {
                switch (win.menu) {
                case "audio": return audio
                case "power": return power
                case "network": return network
                case "bluetooth": return bluetooth
                case "notifications": return notifications
                case "calendar": return calendar
                case "music": return music
                case "launcher": return launcherMenu
                }
                return null
            }
        }
    }

    Component { id: audio; AudioMenu {} }
    Component { id: power; PowerMenu {} }
    Component { id: network; NetworkMenu {} }
    Component { id: bluetooth; BluetoothMenu {} }
    Component { id: notifications; NotificationsMenu {} }
    Component { id: calendar; CalendarMenu {} }
    Component { id: music; MusicMenu {} }
    Component { id: launcherMenu; Launcher {} }
}
