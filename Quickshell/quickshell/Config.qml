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

    // The compositor the shell runs in: "hyprland" or "sway" (anything else is treated
    // like Hyprland). The bar's workspaces, the launcher and the apps below follow it.
    readonly property string compositor: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") ? "hyprland"
                                       : Quickshell.env("SWAYSOCK") ? "sway" : "hyprland"
    readonly property bool sway: compositor === "sway"

    // The compositor's config folder (~/.config/hypr or ~/.config/sway): both have the same
    // scripts/ (default-app.sh, wallpaper.sh)
    readonly property string wmConfig: Quickshell.env("HOME") + "/.config/" + (sway ? "sway" : "hypr")

    // Audio mixer (the gear in the audio menu, right click on the microphone)
    readonly property string audioMixer: sway ? "pavucontrol" : "hyprpwcenter"

    function wmScript(name) {
        return wmConfig + "/scripts/" + name
    }

    function script(name) {
        return scripts + "/" + name
    }
}
