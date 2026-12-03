#!/usr/bin/env bash
# Screenshot of a region (Print): annotate and save it in swappy if it's installed;
# otherwise save it to ~/Pictures/Screenshots and copy it to the clipboard.

geometry="$(slurp)" || exit 0   # Escape cancels

if command -v swappy >/dev/null 2>&1; then
  grim -g "$geometry" - | swappy -f -
  exit
fi

dir="$(xdg-user-dir PICTURES 2>/dev/null || echo "$HOME/Pictures")/Screenshots"
mkdir -p "$dir"
file="$dir/screenshot-$(date +%Y%m%d-%H%M%S).png"
grim -g "$geometry" "$file" || exit 1
wl-copy --type image/png < "$file"
notify-send -a "Screenshot" -i "$file" "Screenshot" "Saved to $file and copied to the clipboard"
