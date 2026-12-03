#!/usr/bin/env bash
# Locks the screen with swaylock (SUPER+L, the power menu, swayidle): the current wallpaper
# behind and the colors from ~/.config/swaylock/config (matugen, scripts/wallpaper.sh).
# -f: returns once the screen is locked, so swayidle can suspend right after.

pgrep -xu "$USER" swaylock >/dev/null && exit 0

args=(-f)
wall="$HOME/.local/state/wallpaper/current"
[ -e "$wall" ] && args+=(-i "$(realpath "$wall")" -s fill)
exec swaylock "${args[@]}"
