// The window the menus open in: it covers the bar's screen below the bar (so clicking another
// bar item switches menus), is see-through, and closes the menu on a click anywhere outside
// it or on Escape. It takes the keyboard while it's open (search and password fields).
// launcher: this one shows the app launcher only, centered; it has its own layer namespace
// (quickshell-launcher) so Hyprland blurs behind it (hyprland.lua).
// A small triangle on the menu's top edge points at the bar item that opened it.
import QtQuick
import QtQuick.Shapes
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
        // Calendar and launcher centered, a tray app's menu under its icon, the rest at the
        // right, 8px under the bar
        x: win.menu === "launcher" || win.menu === "calendar" ? Math.round((win.width - width) / 2)
         : win.menu === "tray" && Menus.openerX >= 0
            ? Math.round(Math.max(10, Math.min(win.width - width - 10, Menus.openerX - width / 2)))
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
                case "tray": return trayMenu
                }
                return null
            }
        }
    }

    // The pointer: a triangle of the menu's border (its gradient's color there) open into the
    // menu, filling the gap up to the bar, over the bar item that opened it
    Shape {
        id: pointer

        readonly property real w: 20                 // base
        readonly property real h: box.y              // up to the bar
        readonly property real t: 3                  // Frame's border
        readonly property real s: (w / 2) / h        // half-width per pixel of height
        readonly property real apex: t * Math.sqrt(1 + s * s) / s   // the inner triangle's tip
        // On the menu: not over its rounded corners
        readonly property real margin: Theme.radius + t + w / 2 + 4
        readonly property real cx: Math.max(margin, Math.min(box.width - margin, Menus.openerX - box.x))
        // The border's gradient (Frame: 45°, bottom left -> top right) where the pointer is
        readonly property real k: (cx * box.width + box.height * box.height)
                                  / (box.width * box.width + box.height * box.height)

        visible: win.menu !== "" && win.menu !== "launcher" && Menus.openerX >= 0 && loader.item !== null
                 && box.width > 2 * margin
        x: box.x + cx - w / 2
        y: 0
        width: w
        height: h + t
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeWidth: -1
            strokeColor: "transparent"
            fillColor: Theme.alpha(Theme.mix(Theme.primary, Theme.tertiary, pointer.k), 0.93)
            startX: 0; startY: pointer.h
            PathLine { x: pointer.w / 2; y: 0 }
            PathLine { x: pointer.w; y: pointer.h }
            PathLine { x: 0; y: pointer.h }
        }
        // Inside: the menu's background, down over its top border so they join
        ShapePath {
            strokeWidth: -1
            strokeColor: "transparent"
            fillColor: Theme.bg
            startX: pointer.w / 2 - pointer.s * (pointer.h + pointer.t - pointer.apex); startY: pointer.h + pointer.t
            PathLine { x: pointer.w / 2; y: pointer.apex }
            PathLine { x: pointer.w / 2 + pointer.s * (pointer.h + pointer.t - pointer.apex); y: pointer.h + pointer.t }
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
    Component { id: trayMenu; TrayMenu {} }
}
