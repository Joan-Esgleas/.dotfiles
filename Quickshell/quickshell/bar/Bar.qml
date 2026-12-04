// The bar (was Waybar): on Config.output, 10px from the screen's sides and 7px from the top,
// with the same gradient border as Hyprland's windows.
//   left:   workspaces, taskbar, active window's title
//   center: clock (opens the calendar)
//   right:  tray, network, bluetooth, volume (hover: microphone and slider),
//           battery (laptops), notifications, power
// Clicking network, bluetooth, the volume, the bell, the clock or power opens its menu
// (menus/); clicking it again or anywhere else closes it.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs
import qs.widgets
import qs.services

PanelWindow {
    id: bar

    screen: Config.barScreen
    anchors {
        top: true
        left: true
        right: true
    }
    margins {
        top: 7
        left: 10
        right: 10
    }
    implicitHeight: 42
    color: "transparent"
    Component.onCompleted: Menus.barLeft = margins.left
    WlrLayershell.namespace: "quickshell-bar"

    GradientShape {
        anchors.fill: parent
        radius: 10
        thickness: 3
        from: Theme.alpha(Theme.primary, 0.93)
        to: Theme.alpha(Theme.tertiary, 0.93)
    }

    Rectangle {
        id: inside
        anchors.fill: parent
        anchors.margins: 3
        radius: 7
        color: Theme.bg

        RowLayout {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 10
            width: Math.min(implicitWidth, clock.x - 20)
            spacing: 0

            Workspaces {
                screen: bar.screen
                Layout.rightMargin: 14
            }
            Taskbar {
                screen: bar.screen
                Layout.rightMargin: 6
            }
            Txt {
                Layout.fillWidth: true
                Layout.maximumWidth: 700
                text: ToplevelManager.activeToplevel?.title ?? ""
                color: Theme.primary
                opacity: 0.4
                font.pixelSize: 18
            }
        }

        BarText {
            id: clock
            anchors.centerIn: parent
            text: Qt.formatDateTime(time.date, "HH:mm - dd/MM/yy")
            onClicked: Menus.toggle("calendar", clock)

            SystemClock {
                id: time
                precision: SystemClock.Minutes
            }
        }

        RowLayout {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.rightMargin: 8
            spacing: 0

            Tray {
                window: bar
                Layout.rightMargin: 6
            }
            BarNetwork {}
            BarBluetooth {}
            BarAudio {}
            BarBattery {}
            BarText {
                id: bell
                text: Notifs.bell.text
                color: Notifs.bell.class === "unread" ? Theme.tertiary
                     : Notifs.bell.class === "dnd" || Notifs.bell.class === "off" ? Theme.outline
                     : Theme.primary
                onClicked: m => {
                    if (m.button === Qt.RightButton)
                        Notifs.run(["dnd"])
                    else
                        Menus.toggle("notifications", bell)
                }
            }
            BarText {
                id: powerButton
                text: "⏻"
                color: Theme.error
                onClicked: Menus.toggle("power", powerButton)
            }
        }
    }
}
