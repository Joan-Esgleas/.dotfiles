#!/usr/bin/env bash
# Power backend for the eww power menu.
#
#   power.sh profiles            JSON: the current power profile and which ones exist
#   power.sh profile <name>      set the power profile (power-saver, balanced, performance)
#   power.sh info                JSON: "user@host" and "up 2 hours, 5 minutes"
#   power.sh idle                "true" while the idle inhibitor is on
#   power.sh idle-toggle         keep awake: no auto-lock, screen off or suspend (hypridle)
#   power.sh lock | logout | reload | reboot | shutdown

MENU="$(dirname "$(realpath "$0")")/menu.sh"
# hypridle honors systemd "idle" inhibitor locks: one is held while this process runs
INHIBITOR="^systemd-inhibit .*eww-idle-inhibitor"

case "$1" in
  profiles)
    # {"current":"balanced","power-saver":true,"balanced":true,"performance":false}
    current="$(powerprofilesctl get 2>/dev/null)"
    list="$(powerprofilesctl list 2>/dev/null)"
    has() { grep -qE "^[* ]*$1:$" <<< "$list" && echo true || echo false; }
    echo "{\"current\":\"$current\",\"power-saver\":$(has power-saver),\"balanced\":$(has balanced),\"performance\":$(has performance)}"
    ;;
  profile)
    case "$2" in
      power-saver|balanced|performance) powerprofilesctl set "$2" ;;
    esac
    ;;
  idle)
    pgrep -f "$INHIBITOR" >/dev/null && echo true || echo false
    ;;
  idle-toggle)
    if ! pkill -f "$INHIBITOR"; then
      setsid -f systemd-inhibit --what=idle --who=eww --why=eww-idle-inhibitor \
        sleep infinity >/dev/null 2>&1
    fi
    ;;
  info)
    echo "{\"title\":\"$(id -un)@$(uname -n)\",\"uptime\":\"$(uptime -p)\"}"
    ;;
  lock)
    "$MENU" close
    pidof hyprlock >/dev/null || setsid -f hyprlock >/dev/null 2>&1
    ;;
  logout)
    "$MENU" close
    setsid -f hyprshutdown -t "Logging out..." >/dev/null 2>&1
    ;;
  reload)
    "$MENU" close
    hyprctl reload >/dev/null
    ;;
  reboot)
    "$MENU" close
    # hyprshutdown closes the apps gracefully before running the command
    setsid -f hyprshutdown -t "Restarting..." -p "systemctl reboot" >/dev/null 2>&1
    ;;
  shutdown)
    "$MENU" close
    setsid -f hyprshutdown -t "Shutting down..." -p "systemctl poweroff" >/dev/null 2>&1
    ;;
  *)
    sed -n '2,9p' "$0"; exit 1
    ;;
esac
