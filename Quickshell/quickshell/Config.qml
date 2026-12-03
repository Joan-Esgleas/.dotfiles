pragma Singleton
// Where the bar goes and where the backends are
import QtQuick
import Quickshell

Singleton {
    id: root

    // The monitor with the bar (and its menus); if it isn't connected, the first one
    readonly property string output: "HDMI-A-1"

    readonly property var barScreen: {
        const screens = Quickshell.screens
        for (let i = 0; i < screens.length; i++)
            if (screens[i].name === output)
                return screens[i]
        return screens.length > 0 ? screens[0] : null
    }

    // Workspaces that always have a dot in the bar, even with no windows
    readonly property var persistentWorkspaces: [1, 2, 3]

    readonly property string scripts: Quickshell.shellPath("scripts")

    function script(name) {
        return scripts + "/" + name
    }
}
