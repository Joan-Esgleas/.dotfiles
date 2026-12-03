#!/usr/bin/env bash
# Power backend for the power menu (Quickshell); the menu closes itself before an action.
#
#   power.sh profiles            JSON: the current power profile and which ones exist
#   power.sh profile <name>      set the power profile (power-saver, balanced, performance)
#   power.sh info                JSON: "user@host" and "up 2 hours, 5 minutes"
#   power.sh idle                "true" while the idle inhibitor is on
#   power.sh idle-toggle         keep awake: no auto-lock, screen off or suspend (hypridle/swayidle)
#   power.sh lock | logout | reload | reboot | shutdown
#
# Works in Hyprland and in Sway (~/.config/sway/scripts: lock.sh, idle.sh).

# hypridle honors systemd "idle" inhibitor locks: one is held while this process runs.
# swayidle doesn't, so in Sway keeping awake stops swayidle (idle.sh starts it again).
INHIBITOR="^systemd-inhibit .*qs-idle-inhibitor"
SWAY_SCRIPTS="$HOME/.config/sway/scripts"
[ -n "$SWAYSOCK" ] && [ -z "$HYPRLAND_INSTANCE_SIGNATURE" ] && sway=1 || sway=""

# Power profiles over D-Bus: the same API from power-profiles-daemon (Arch, Hyprland PC) and
# tuned-ppd (Fedora), which has no powerprofilesctl
ppd() {
  local verb="$1"; shift
  busctl --system "$verb" org.freedesktop.UPower.PowerProfiles /org/freedesktop/UPower/PowerProfiles \
    org.freedesktop.UPower.PowerProfiles "$@"
}

case "$1" in
  profiles)
    # {"current":"balanced","power-saver":true,"balanced":true,"performance":false}
    current="$(ppd get-property ActiveProfile 2>/dev/null | sed -n 's/^s "\(.*\)"$/\1/p')"
    list="$(ppd get-property Profiles 2>/dev/null)"
    has() { grep -q "\"Profile\" s \"$1\"" <<< "$list" && echo true || echo false; }
    echo "{\"current\":\"$current\",\"power-saver\":$(has power-saver),\"balanced\":$(has balanced),\"performance\":$(has performance)}"
    ;;
  profile)
    case "$2" in
      power-saver|balanced|performance) ppd set-property ActiveProfile s "$2" ;;
    esac
    ;;
  idle)
    if [ -n "$sway" ]; then
      pgrep -xu "$USER" swayidle >/dev/null && echo false || echo true
    else
      pgrep -f "$INHIBITOR" >/dev/null && echo true || echo false
    fi
    ;;
  idle-toggle)
    if [ -n "$sway" ]; then
      pkill -xu "$USER" swayidle || setsid -f "$SWAY_SCRIPTS/idle.sh" >/dev/null 2>&1
    elif ! pkill -f "$INHIBITOR"; then
      setsid -f systemd-inhibit --what=idle --who=quickshell --why=qs-idle-inhibitor \
        sleep infinity >/dev/null 2>&1
    fi
    ;;
  info)
    echo "{\"title\":\"$(id -un)@$(uname -n)\",\"uptime\":\"$(uptime -p)\"}"
    ;;
  lock)
    [ -n "$sway" ] && exec "$SWAY_SCRIPTS/lock.sh"
    pidof hyprlock >/dev/null || setsid -f hyprlock >/dev/null 2>&1
    ;;
  logout)
    [ -n "$sway" ] && exec swaymsg exit >/dev/null
    setsid -f hyprshutdown -t "Logging out..." >/dev/null 2>&1
    ;;
  reload)
    [ -n "$sway" ] && exec swaymsg reload >/dev/null
    hyprctl reload >/dev/null
    ;;
  reboot)
    [ -n "$sway" ] && exec systemctl reboot
    # hyprshutdown closes the apps gracefully before running the command
    setsid -f hyprshutdown -t "Restarting..." -p "systemctl reboot" >/dev/null 2>&1
    ;;
  shutdown)
    [ -n "$sway" ] && exec systemctl poweroff
    setsid -f hyprshutdown -t "Shutting down..." -p "systemctl poweroff" >/dev/null 2>&1
    ;;
  *)
    sed -n '2,11p' "$0"; exit 1
    ;;
esac
