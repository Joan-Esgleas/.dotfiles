#!/usr/bin/env bash
# Applies the default applications from ~/.config/sway/default-apps.conf:
#   - file types and links  -> ~/.config/mimeapps.list (xdg-mime)
#   - terminal for KDE apps -> kdeglobals [General] (only if kwriteconfig6 is installed)
#   - terminal for GTK/GLib and others -> ~/.config/xdg-terminals.list (xdg-terminal-exec)
# Run at login by the sway config; run it by hand after editing the conf file.

CONF="$HOME/.config/sway/default-apps.conf"

# File types for each group name used in the conf file
declare -A MIME_GROUPS=(
  [browser]="text/html application/xhtml+xml x-scheme-handler/http x-scheme-handler/https x-scheme-handler/about x-scheme-handler/unknown"
  [filemanager]="inode/directory"
  [pdf]="application/pdf"
  [text]="text/plain text/markdown text/x-shellscript application/x-shellscript text/x-python text/x-csrc text/x-chdr text/x-c++src text/x-lua text/css application/json application/toml application/x-yaml text/x-log"
  [mail]="x-scheme-handler/mailto"
  [calendar]="text/calendar application/ics x-scheme-handler/webcal"
  [image]="image/png image/jpeg image/gif image/webp image/bmp image/svg+xml image/tiff"
  [video]="video/mp4 video/webm video/x-matroska video/mpeg video/quicktime video/x-msvideo"
  [audio]="audio/mpeg audio/flac audio/ogg audio/x-wav audio/wav audio/mp4 audio/x-opus+ogg"
)

errors=0
warn() { echo "default-apps: $*" >&2; errors=1; }

# Finds a .desktop file by name in the XDG data dirs
desktop_path() {
  local d
  for d in "${XDG_DATA_HOME:-$HOME/.local/share}" ${XDG_DATA_DIRS//:/ }; do
    [ -f "$d/applications/$1" ] && { echo "$d/applications/$1"; return 0; }
  done
  [ -f "/usr/share/applications/$1" ] && { echo "/usr/share/applications/$1"; return 0; }
  return 1
}

set_terminal() {
  local desktop="$1" path exec_cmd kdeglobals
  path="$(desktop_path "$desktop")" || { warn "terminal: $desktop not found"; return; }
  # Command of the terminal (first word of Exec=), for KDE's TerminalApplication
  exec_cmd="$(grep -m1 '^Exec=' "$path" | sed 's/^Exec=//; s/ .*//')"

  # KDE apps (Terminal=true apps, "Open Terminal"), if any is installed. Write to the real
  # file: ~/.config/kdeglobals is a stow link and KConfig would replace the link with a copy.
  if command -v kwriteconfig6 >/dev/null 2>&1; then
    kdeglobals="$(realpath "$HOME/.config/kdeglobals" 2>/dev/null || echo "$HOME/.config/kdeglobals")"
    kwriteconfig6 --file "$kdeglobals" --group General --key TerminalApplication "$exec_cmd"
    kwriteconfig6 --file "$kdeglobals" --group General --key TerminalService "$desktop"
  fi

  # GLib/GTK apps and anything else that launches a terminal through xdg-terminal-exec
  echo "$desktop" > "$HOME/.config/xdg-terminals.list"
  command -v xdg-terminal-exec >/dev/null 2>&1 ||
    warn "xdg-terminal-exec is not installed: GTK apps won't find $desktop (see requirements.txt)"
}

[ -f "$CONF" ] || { warn "$CONF not found"; exit 1; }

while IFS= read -r line; do
  line="${line%%#*}"                                   # strip comments
  [[ "$line" == *=* ]] || continue
  key="$(echo "${line%%=*}" | xargs)"
  value="$(echo "${line#*=}" | xargs)"
  [ -n "$key" ] && [ -n "$value" ] || continue

  if [ "$key" = terminal ]; then
    set_terminal "$value"
    continue
  fi

  if [[ "$key" == */* ]]; then
    mimes="$key"                                       # a single file type
  elif [ -n "${MIME_GROUPS[$key]}" ]; then
    mimes="${MIME_GROUPS[$key]}"
  else
    warn "unknown name '$key' (use a group name or a file type like application/zip)"
    continue
  fi
  desktop_path "$value" >/dev/null || { warn "$key: $value not found"; continue; }
  # shellcheck disable=SC2086
  xdg-mime default "$value" $mimes
done < "$CONF"

exit $errors
