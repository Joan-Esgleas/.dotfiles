//@ pragma UseQApplication
// The desktop shell: the bar, its menus and the app launcher (Quickshell).
//
//   bar/       the bar: workspaces, taskbar, window title, clock, tray, network,
//              bluetooth, volume, notifications bell, power
//   menus/     what the bar opens (one at a time): calendar, audio, network, bluetooth,
//              notifications, power, YouTube Music, and the launcher (SUPER+SPACE)
//   services/  shared state (which menu is open, audio, YouTube Music, the bell)
//   widgets/   pieces the menus share
//   scripts/   backends the menus run (nmcli, bluetoothctl, ddcutil, calendars, ...)
//
// Runs in Hyprland or Sway (Config.compositor).
// Open and close menus from outside (Hyprland/Sway binds, scripts):
//   qs ipc call menu toggle <audio|power|network|bluetooth|notifications|calendar|music|launcher>
//   qs ipc call menu wallpaper      the power menu with the wallpaper picker unfolded
//   qs ipc call menu close
// Colors come from the wallpaper (matugen writes colors.json, Theme.qml follows it).
import QtQuick
import Quickshell
import Quickshell.Io
import qs.bar
import qs.menus
import qs.services

ShellRoot {
    Bar {}

    // Today's calendar, read now so the calendar menu opens with it
    Component.onCompleted: Agenda.show("")

    // Menus sit under the bar on its screen; the launcher has its own window so Hyprland
    // can blur behind it (its background is see-through, see hyprland.lua)
    MenuWindow { launcher: false }
    MenuWindow { launcher: true }

    IpcHandler {
        target: "menu"

        function toggle(name: string): void { Menus.toggle(name) }
        function open(name: string): void { Menus.open(name) }
        function close(): void { Menus.close() }
        function wallpaper(): void { Menus.open("power", true) }
        function current(): string { return Menus.current }
    }
}
