// A dot per workspace (always 1-3, plus any other that exists), the active one on this screen
// stretched into a pill with the border's gradient. Brighter: has windows. Red: urgent.
// Hyprland or Sway (Config.sway): in Sway a workspace only exists while it has windows or is
// shown, so an existing one counts as not empty.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.I3
import qs
import qs.widgets

Row {
    id: root

    property var screen
    readonly property bool sway: Config.sway
    readonly property var monitor: !sway && screen ? Hyprland.monitorFor(screen) : null
    readonly property var all: sway ? I3.workspaces.values : Hyprland.workspaces.values
    readonly property var ids: {
        const set = new Set(Config.persistentWorkspaces)
        for (let i = 0; i < all.length; i++)
            if (number(all[i]) > 0)
                set.add(number(all[i]))
        return Array.from(set).sort((a, b) => a - b)
    }

    spacing: 8

    // Workspace number (named workspaces have none: -1 in Sway, negative ids in Hyprland)
    function number(ws) {
        return sway ? ws.number : ws.id
    }

    function workspace(id) {
        for (let i = 0; i < all.length; i++)
            if (number(all[i]) === id)
                return all[i]
        return null
    }

    Repeater {
        model: root.ids

        Item {
            id: dot

            required property int modelData
            readonly property var ws: root.workspace(modelData)
            readonly property bool active: root.sway
                ? (ws?.active ?? false) && ws?.monitor?.name === root.screen?.name
                : root.monitor?.activeWorkspace?.id === modelData
            readonly property bool empty: !ws || (!root.sway && ws.toplevels.values.length === 0)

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
                    if (root.sway)
                        I3.dispatch(`workspace number ${dot.modelData}`)
                    else if (dot.ws)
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
