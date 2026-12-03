#!/usr/bin/env bash
# What hypridle did in Hyprland: lock after 10 minutes, screen off at 11, suspend at 30, and
# lock before suspending. Started by the sway config; the power menu's "keep awake" stops
# swayidle and starts it again with this script.

LOCK="$HOME/.config/sway/scripts/lock.sh"

exec swayidle -w \
  timeout 600  'loginctl lock-session' \
  timeout 660  'swaymsg "output * power off"' \
       resume  'swaymsg "output * power on"' \
  timeout 1800 'systemctl suspend' \
  before-sleep "$LOCK" \
  after-resume 'swaymsg "output * power on"' \
  lock         "$LOCK" \
  unlock       "pkill -xu $USER -SIGUSR1 swaylock"
