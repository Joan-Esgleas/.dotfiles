// System tray. Click: activate (or its menu, for apps that only have one).
// Right click: its menu. Middle click: secondary action. Scroll: sent to the app.
import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Widgets
import qs

Row {
    id: root

    property var window

    spacing: 6

    Repeater {
        model: SystemTray.items.values

        MouseArea {
            id: item

            required property var modelData

            width: 26
            height: 36
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: m => {
                if (m.button === Qt.MiddleButton) {
                    modelData.secondaryActivate()
                } else if (m.button === Qt.LeftButton && !modelData.onlyMenu) {
                    modelData.activate()
                } else if (modelData.hasMenu) {
                    const p = item.mapToItem(null, 0, item.height)
                    modelData.display(root.window, p.x, p.y + 6)
                }
            }
            onWheel: w => modelData.scroll(w.angleDelta.y / 120, false)

            IconImage {
                anchors.centerIn: parent
                implicitSize: 23
                source: item.modelData.icon
            }
        }
    }
}
