#!/usr/bin/env bash
# Opens the app set in ~/.config/sway/default-apps.conf for a given name.
# Read on every call, so editing the conf file changes the keybinds right away.
#
#   default-app.sh terminal      the terminal, in the same folder as the focused terminal
#   default-app.sh browser       (or filemanager, pdf, text, mail...: any name in the conf)

CONF="$HOME/.config/sway/default-apps.conf"
key="$1"

if [ -z "$key" ]; then
  sed -n '2,7p' "$0"; exit 1
fi

# Value of "key = something.desktop" in the conf file (comments and spaces stripped)
app="$(sed -n "s/#.*//; s/^[[:space:]]*$key[[:space:]]*=[[:space:]]*//p" "$CONF" | tail -n1 | xargs)"
if [ -z "$app" ]; then
  notify-send "default-app.sh" "No app set for '$key' in $CONF"
  exit 1
fi

if [ "$key" = terminal ]; then
  # If the focused window is a terminal running a shell, open the new one in the same
  # folder. Any terminal starts its shell in the folder it was launched from.
  cwd="$HOME"
  win_pid="$(swaymsg -t get_tree | jq -r '.. | objects | select(.focused == true) | .pid // empty' | head -n1)"
  if [[ -n $win_pid ]]; then
    # The shell is the newest direct child of the terminal process
    shell_pid="$(pgrep -nP "$win_pid")"
    if [[ -n $shell_pid ]]; then
      dir="$(readlink -f "/proc/$shell_pid/cwd" 2>/dev/null)"
      exe="$(readlink -f "/proc/$shell_pid/exe" 2>/dev/null)"
      # Only trust it if the child really is a shell listed in /etc/shells
      if [[ -d $dir && -n $exe ]] && grep -qs "/${exe##*/}$" /etc/shells; then
        cwd="$dir"
      fi
    fi
  fi
  cd "$cwd" || cd "$HOME"
fi

exec gtk-launch "$app"
