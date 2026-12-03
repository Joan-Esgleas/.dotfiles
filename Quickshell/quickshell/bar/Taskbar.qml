// An icon per window on this screen. Click: focus it. Middle click: close it.
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs

Row {
    id: root

    property var screen

    spacing: 2

    function onThisScreen(t) {
        const s = t.screens
        for (let i = 0; i < s.length; i++)
            if (s[i].name === root.screen?.name)
                return true
        return false
    }

    function icon(appId) {
        const entry = DesktopEntries.heuristicLookup(appId)
        return Quickshell.iconPath(entry?.icon || appId, "application-x-executable")
    }

    Repeater {
        model: ToplevelManager.toplevels.values.filter(t => root.onThisScreen(t))

        MouseArea {
            id: item

            required property var modelData

            width: 35
            height: 36
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            onClicked: m => {
                if (m.button === Qt.MiddleButton)
                    modelData.close()
                else
                    modelData.activate()
            }

            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                radius: 6
                color: item.containsMouse ? Theme.hover : "transparent"
            }

            IconImage {
                anchors.centerIn: parent
                implicitSize: 25
                source: root.icon(item.modelData.appId)
            }
        }
    }
}
