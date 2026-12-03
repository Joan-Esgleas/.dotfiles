#!/usr/bin/env bash
# The dunst progress popup for the volume and brightness keys (the same as in Hyprland).
#
#   osd.sh volume | mute | brightness

case "$1" in
  volume)
    VOLUME=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ | awk '{printf "%d", $2*100}')
    dunstify -a "Volume" -r 9993 -h int:value:"$VOLUME" -i /dev/null "Volume: $VOLUME%" -t 2000
    ;;
  mute)
    dunstify -a "Volume" -r 9993 -i /dev/null "Mute/Unmute" -t 2000
    ;;
  brightness)
    BRIGHTNESS=$(brightnessctl g | awk -v max="$(brightnessctl m)" '{printf "%d", ($1/max)*100}')
    dunstify -a "Brightness" -r 9994 -h int:value:"$BRIGHTNESS" -i /dev/null "Brightness: $BRIGHTNESS%" -t 2000
    ;;
  *)
    sed -n '2,4p' "$0"; exit 1
    ;;
esac
