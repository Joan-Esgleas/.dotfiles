pragma Singleton
// Colors and fonts. The palette is generated from the wallpaper by matugen
// (~/.config/matugen/templates/quickshell-colors.json -> colors.json next to this file) and
// followed live: changing the wallpaper recolors the bar and menus without a restart.
// Without colors.json the defaults below are used.
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    // Material's "on_X" colors (text on X) are named XFg here: a property called onSurface or
    // onPrimary reads as black, QML takes it for the handler of surface/primary's change signal
    readonly property color primary: pick("primary")
    readonly property color primaryFg: pick("on_primary")
    readonly property color primaryContainer: pick("primary_container")
    readonly property color primaryContainerFg: pick("on_primary_container")
    readonly property color secondary: pick("secondary")
    readonly property color secondaryContainer: pick("secondary_container")
    readonly property color tertiary: pick("tertiary")
    readonly property color tertiaryFg: pick("on_tertiary")
    readonly property color surface: pick("surface")
    readonly property color surfaceContainer: pick("surface_container")
    readonly property color surfaceContainerHigh: pick("surface_container_high")
    readonly property color surfaceFg: pick("on_surface")
    readonly property color surfaceVariantFg: pick("on_surface_variant")
    readonly property color outline: pick("outline")
    readonly property color outlineVariant: pick("outline_variant")
    readonly property color error: pick("error")
    readonly property color errorFg: pick("on_error")

    // Dark color with the wallpaper's hue (surface is almost black for every image)
    readonly property color bg: mix(secondaryContainer, surface, 0.4)
    readonly property color card: alpha(surfaceContainerHigh, 0.75)
    readonly property color hover: alpha(primary, 0.14)
    readonly property color text: surfaceFg
    readonly property color dim: surfaceVariantFg

    readonly property string font: "JetBrainsMono Nerd Font"
    readonly property int radius: 10

    // c with opacity a
    function alpha(c, a) {
        return Qt.rgba(c.r, c.g, c.b, a)
    }

    // a and b blended: t = 0 is a, t = 1 is b (like GTK's mix())
    function mix(a, b, t) {
        return Qt.rgba(a.r * (1 - t) + b.r * t, a.g * (1 - t) + b.g * t,
                       a.b * (1 - t) + b.b * t, a.a * (1 - t) + b.a * t)
    }

    // The palette as matugen wrote it; a color missing from it (or no file) uses its default.
    property var colors: ({})
    readonly property var defaults: ({
        "primary": "#b8ce9a",
        "on_primary": "#243510",
        "primary_container": "#5d7145",
        "on_primary_container": "#ffffff",
        "secondary": "#c1cab1",
        "secondary_container": "#444c39",
        "tertiary": "#9bd1c2",
        "on_tertiary": "#00382e",
        "surface": "#131410",
        "surface_container": "#1f201c",
        "surface_container_high": "#292a26",
        "on_surface": "#e4e3dc",
        "on_surface_variant": "#c5c8bb",
        "outline": "#8f9286",
        "outline_variant": "#44483e",
        "error": "#ffb4ab",
        "on_error": "#690005"
    })

    function pick(name) {
        const c = colors[name]
        return typeof c === "string" && /^#[0-9a-fA-F]{6,8}$/.test(c) ? c : defaults[name]
    }

    FileView {
        id: file
        path: Quickshell.shellPath("colors.json")
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                root.colors = JSON.parse(file.text())
            } catch (e) {
                console.warn("Theme: colors.json isn't valid JSON, keeping the current colors")
            }
        }
    }
}
