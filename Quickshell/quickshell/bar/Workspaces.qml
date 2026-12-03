// A dot per workspace (always 1-3, plus any other that exists), the active one on this screen
// stretched into a pill with the border's gradient. Brighter: has windows. Red: urgent.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs
import qs.widgets

Row {
    id: root

    property var screen
    readonly property var monitor: screen ? Hyprland.monitorFor(screen) : null
    readonly property var ids: {
        const set = new Set(Config.persistentWorkspaces)
        const all = Hyprland.workspaces.values
        for (let i = 0; i < all.length; i++)
            if (all[i].id > 0)
                set.add(all[i].id)
        return Array.from(set).sort((a, b) => a - b)
    }

    spacing: 8

    function workspace(id) {
        const all = Hyprland.workspaces.values
        for (let i = 0; i < all.length; i++)
            if (all[i].id === id)
                return all[i]
        return null
    }

    Repeater {
        model: root.ids

        Item {
            id: dot

            required property int modelData
            readonly property var ws: root.workspace(modelData)
            readonly property bool active: root.monitor?.activeWorkspace?.id === modelData
            readonly property bool empty: !ws || ws.toplevels.values.length === 0

            width: active ? 36 : 14
            height: 14
            anchors.verticalCenter: parent?.verticalCenter

            Behavior on width {
                NumberAnimation { duration: 250; easing.type: Easing.OutCubic }
            }

            Rectangle {
                anchors.fill: parent
                radius: 7
                opacity: dot.active ? 0 : 1
                color: dot.ws?.urgent ? Theme.error
                     : mouse.containsMouse ? Theme.alpha(Theme.primary, 0.75)
                     : Theme.alpha(Theme.primary, dot.empty ? 0.2 : 0.45)

                Behavior on opacity {
                    NumberAnimation { duration: 250 }
                }
            }

            GradientShape {
                anchors.fill: parent
                radius: 7
                angle: 90
                opacity: dot.active ? 1 : 0

                Behavior on opacity {
                    NumberAnimation { duration: 250 }
                }
            }

            MouseArea {
                id: mouse
                anchors.fill: parent
                anchors.margins: -4
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (dot.ws)
                        dot.ws.activate()
                    else if (Hyprland.usingLua)
                        Hyprland.dispatch(`hl.dsp.focus({ workspace = "${dot.modelData}" })`)
                    else
                        Hyprland.dispatch(`workspace ${dot.modelData}`)
                }
            }
        }
    }
}
