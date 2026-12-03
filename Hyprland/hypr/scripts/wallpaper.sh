#!/usr/bin/env bash
# Sets the wallpaper and themes Hyprland, the bar and its menus (Quickshell), dunst, hyprlock and the hyprtoolkit apps
# (audio mixer, polkit, shutdown) with colors taken from it (matugen).
#
#   wallpaper.sh <image>   use that image
#   wallpaper.sh next      next image in ~/.config/Wallpapers
#   wallpaper.sh pick      choose one in the wallpaper picker (the bar's power menu)
#   wallpaper.sh restore   at login: start hyprpaper with the last wallpaper
#
# hyprpaper.conf points at ~/.local/state/wallpaper/current, a link to the chosen image.

WALL_DIR="$HOME/.config/Wallpapers"
DEFAULT="$WALL_DIR/fierwatchWallpaper.jpg"
LINK="$HOME/.local/state/wallpaper/current"
HYPR_COLORS="$HOME/.config/hypr/colors.lua"
# All the files matugen generates (see ~/.config/matugen/config.toml)
GENERATED=("$HYPR_COLORS" "$HOME/.config/quickshell/colors.json"
           "$HOME/.config/hypr/colors-hyprtoolkit.conf" "$HOME/.config/hypr/colors-hyprlock.conf"
           "$HOME/.config/dunst/dunstrc.d/colors.conf")

mkdir -p "$(dirname "$LINK")"

images() {
  find -L "$WALL_DIR" -maxdepth 1 -type f \
    \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \) | sort
}

start_hyprpaper() {
  pkill -x hyprpaper
  hyprpaper >/dev/null 2>&1 &
  disown
}

# Generates the color files from the image, then reloads what is running.
# The bar follows its colors.json by itself; hyprlock reads its colors on every lock, other
# hyprtoolkit apps the next time they open.
make_colors() {
  if command -v matugen >/dev/null 2>&1; then
    # scheme-content keeps the image's own colors; the default (tonal-spot) gives
    # almost the same pastel/black palette for every image
    matugen image "$1" --mode dark --type scheme-content --source-color-index 0 >/dev/null ||
      notify-send "wallpaper.sh" "matugen failed to generate colors"
  else
    notify-send "wallpaper.sh" "Install matugen to theme Hyprland and the bar from the wallpaper"
  fi
  hyprctl reload >/dev/null
  pkill -SIGUSR2 -x waybar   # the fallback bar, if it's the one running
  dunstctl reload >/dev/null 2>&1
}

set_wallpaper() {
  local img
  img="$(realpath "$1")" || exit 1
  ln -sfn "$img" "$LINK"
  start_hyprpaper
  make_colors "$img"
}

case "$1" in
  restore)
    [ -e "$LINK" ] || ln -sfn "$DEFAULT" "$LINK"
    start_hyprpaper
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
    sed -n '2,8p' "$0"; exit 1
    ;;
  *)
    set_wallpaper "$1"
    ;;
esac
