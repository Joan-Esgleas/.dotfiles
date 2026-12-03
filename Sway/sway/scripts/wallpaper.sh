#!/usr/bin/env bash
# Sets the wallpaper and themes Sway, the bar and its menus (Quickshell), dunst and swaylock
# with colors taken from it (matugen, ~/.config/matugen/sway.toml).
#
#   wallpaper.sh <image>   use that image
#   wallpaper.sh next      next image in ~/.config/Wallpapers
#   wallpaper.sh pick      choose one in the wallpaper picker (the bar's power menu)
#   wallpaper.sh restore   at login: start swaybg with the last wallpaper
#
# ~/.local/state/wallpaper/current is a link to the chosen image (swaybg and swaylock use it).

WALL_DIR="$HOME/.config/Wallpapers"
DEFAULT="$WALL_DIR/fierwatchWallpaper.jpg"
LINK="$HOME/.local/state/wallpaper/current"
MATUGEN_CONF="$HOME/.config/matugen/sway.toml"
# All the files matugen generates (see ~/.config/matugen/sway.toml)
GENERATED=("$HOME/.config/sway/colors.conf" "$HOME/.config/quickshell/colors.json"
           "$HOME/.config/swaylock/config" "$HOME/.config/dunst/dunstrc.d/colors.conf")

mkdir -p "$(dirname "$LINK")"

images() {
  find -L "$WALL_DIR" -maxdepth 1 -type f \
    \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \) | sort
}

# swaybg is started here and not by Sway (output * bg), so `swaymsg reload` keeps it
start_swaybg() {
  pkill -xu "$USER" swaybg
  setsid -f swaybg -o '*' -i "$LINK" -m fill >/dev/null 2>&1
}

# Generates the color files from the image, then reloads what is running.
# The bar follows its colors.json by itself; swaylock reads its config on every lock.
make_colors() {
  if command -v matugen >/dev/null 2>&1; then
    # scheme-content keeps the image's own colors; the default (tonal-spot) gives
    # almost the same pastel/black palette for every image
    # (Fedora's matugen 3.x has no --source-color-index: it always takes the main color)
    local extra=()
    matugen image --help 2>/dev/null | grep -q -- --source-color-index && extra=(--source-color-index 0)
    matugen -c "$MATUGEN_CONF" image "$1" --mode dark --type scheme-content "${extra[@]}" >/dev/null ||
      notify-send "wallpaper.sh" "matugen failed to generate colors"
  else
    notify-send "wallpaper.sh" "Install matugen to theme Sway and the bar from the wallpaper"
  fi
  # Sway reads colors.conf on reload (it's included by the config)
  [ -f "${GENERATED[0]}" ] && swaymsg reload >/dev/null
  dunstctl reload >/dev/null 2>&1
}

set_wallpaper() {
  local img
  img="$(realpath "$1")" || exit 1
  ln -sfn "$img" "$LINK"
  start_swaybg
  make_colors "$img"
}

case "$1" in
  restore)
    [ -e "$LINK" ] || ln -sfn "$DEFAULT" "$LINK"
    start_swaybg
    for f in "${GENERATED[@]}"; do
      [ -f "$f" ] || { make_colors "$(realpath "$LINK")"; break; }
    done
    ;;
  next)
    current="$(realpath "$LINK" 2>/dev/null)"
    mapfile -t list < <(images)
    [ ${#list[@]} -eq 0 ] && exit 1
    next="${list[0]}"
    for i in "${!list[@]}"; do
      if [ "$(realpath "${list[$i]}")" = "$current" ]; then
        next="${list[$(( (i + 1) % ${#list[@]} ))]}"
        break
      fi
    done
    set_wallpaper "$next"
    ;;
  pick)
    exec qs ipc call menu wallpaper
    ;;
  "")
    sed -n '2,9p' "$0"; exit 1
    ;;
  *)
    set_wallpaper "$1"
    ;;
esac
