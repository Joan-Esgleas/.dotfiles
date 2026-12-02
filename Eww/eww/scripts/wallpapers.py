#!/usr/bin/env python3
"""Wallpaper picker in the eww power menu (the images in ~/.config/Wallpapers).

  wallpapers.py list        JSON: the images in rows of 3, with their thumbnails
  wallpapers.py set <n>     use image number n of the list (scripts/wallpaper.sh in Hyprland)

Thumbnails are made once with GdkPixbuf (what eww itself uses to load images) and kept in
~/.cache/eww/wallpapers; while they are missing the menu shows a placeholder.
"""
import hashlib
import json
import os
import subprocess
import sys
import time

WALL_DIR = os.path.expanduser("~/.config/Wallpapers")
CURRENT = os.path.expanduser("~/.local/state/wallpaper/current")
SET_WALLPAPER = os.path.expanduser("~/.config/hypr/scripts/wallpaper.sh")
CACHE = os.path.expanduser("~/.cache/eww/wallpapers")
EXTENSIONS = (".jpg", ".jpeg", ".png", ".webp")   # same as wallpaper.sh
PER_ROW = 3
THUMB_WIDTH = 320


def images():
    """Same images and order as wallpaper.sh (find -maxdepth 1 ... | sort)."""
    try:
        names = os.listdir(WALL_DIR)
    except OSError:
        return []
    paths = [os.path.join(WALL_DIR, n) for n in names if n.lower().endswith(EXTENSIONS)]
    return sorted(p for p in paths if os.path.isfile(p))


def thumb_path(path):
    try:
        mtime = os.path.getmtime(path)
    except OSError:
        mtime = 0
    key = hashlib.sha1(f"{os.path.realpath(path)}:{mtime}".encode()).hexdigest()
    return os.path.join(CACHE, key + ".png")


def make_thumbs():
    import gi
    gi.require_version("GdkPixbuf", "2.0")
    from gi.repository import GdkPixbuf
    os.makedirs(CACHE, exist_ok=True)
    for path in images():
        out = thumb_path(path)
        if os.path.exists(out):
            continue
        try:
            pix = GdkPixbuf.Pixbuf.new_from_file_at_scale(path, THUMB_WIDTH, -1, True)
            tmp = f"{out}.{os.getpid()}.tmp"
            pix.savev(tmp, "png", [], [])
            os.replace(tmp, out)
        except Exception:
            pass


def eww(*args):
    subprocess.run(["eww", *args], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def listing():
    try:
        current = os.path.realpath(CURRENT)
    except OSError:
        current = ""
    items, missing = [], False
    for i, path in enumerate(images()):
        thumb = thumb_path(path)
        if not os.path.exists(thumb):
            thumb, missing = "", True
        name = os.path.splitext(os.path.basename(path))[0]
        items.append({"index": i, "name": name.replace("_", " "), "thumb": thumb,
                      "current": os.path.realpath(path) == current})
    if missing:
        # Make them in the background; the next poll shows them
        subprocess.Popen([sys.executable, os.path.abspath(__file__), "_thumbs"],
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, start_new_session=True)
    # Pad the last row so every thumbnail keeps the same width
    while len(items) % PER_ROW:
        items.append({"index": -1, "name": "", "thumb": "", "current": False})
    rows = [items[i:i + PER_ROW] for i in range(0, len(items), PER_ROW)]
    cur = next((it["name"] for it in items if it["current"]), "")
    return {"current": cur, "rows": rows, "count": len(images())}


def set_wallpaper(n):
    paths = images()
    if not 0 <= n < len(paths):
        return
    # wallpaper.sh recolors everything and reloads eww, which resets its variables:
    # reopen the picker afterwards if the menu is still open
    subprocess.run([SET_WALLPAPER, paths[n]], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(0.8)  # eww also reloads by itself when it sees the new colors.scss
    out = subprocess.run(["eww", "active-windows"], capture_output=True, text=True).stdout
    if "power_menu" in out:
        eww("update", "open_menu=power", "wallpaper_open=true",
            "wallpapers=" + json.dumps(listing()))


def main(argv):
    cmd = argv[0] if argv else ""
    if cmd == "list":
        print(json.dumps(listing()))
    elif cmd == "set" and len(argv) > 1 and argv[1].lstrip("-").isdigit():
        # Detach: eww doesn't wait, and this survives the eww reload
        subprocess.Popen([sys.executable, os.path.abspath(__file__), "_set", argv[1]],
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, start_new_session=True)
    elif cmd == "_set":
        set_wallpaper(int(argv[1]))
    elif cmd == "_thumbs":
        make_thumbs()
    else:
        print(__doc__.strip())
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
