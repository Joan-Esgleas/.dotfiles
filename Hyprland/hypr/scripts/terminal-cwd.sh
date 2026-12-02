#!/usr/bin/env bash
# Opens a terminal in the same directory as the focused terminal (like Omarchy).
# If the focused window isn't a terminal running a shell, it opens in $HOME.
# Usage: terminal-cwd.sh [terminal]   (default: alacritty)

terminal="${1:-alacritty}"
cwd="$HOME"

win_pid="$(hyprctl activewindow | awk '/^\s*pid:/ {print $2}')"
if [[ -n $win_pid && $win_pid != -1 ]]; then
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

exec "$terminal" --working-directory "$cwd"
