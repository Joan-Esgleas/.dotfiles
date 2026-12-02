#!/usr/bin/env python3
"""Notifications backend for the eww notifications menu and the Waybar bell (dunst).

  notifications.py list         JSON for the menu (defpoll while it is open)
  notifications.py bar          JSON for Waybar's custom/notifications module
  notifications.py seen         mark everything as read (menu.sh, when the menu opens)
  notifications.py show <id>    show a notification again (to click its action)
  notifications.py rm <id>      remove one from the history
  notifications.py clear        remove them all
  notifications.py dnd          toggle do not disturb (dunst keeps them in the history)

The volume/brightness popups (dunstify -a Volume/Brightness, hyprland.lua) are left out.
"Unread" = newer than the last time the menu was opened ($XDG_RUNTIME_DIR/eww-notif-seen:
"<last open> <the one before>"; the open menu goes by the one before).
After an action the menu and the bell are refreshed right away.
"""
import html
import json
import os
import re
import subprocess
import sys
import textwrap
import time

EWW_DIR = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))
SEEN = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "eww-notif-seen")
SKIP_APPS = {"Volume", "Brightness"}
MAX_SHOWN = 8          # the menu grows with the list
BODY_WIDTH = 38        # characters per line of the body (the menu is 400px wide)
BODY_LINES = 3
WAYBAR_SIGNAL = 9      # "signal" of custom/notifications in waybar/config.jsonc

# Glyph by app name (lowercase substring), else the bell
ICONS = [
    (("mail", "evolution", "thunderbird", "geary"), "󰇮"),
    (("discord", "vesktop", "telegram", "signal", "whatsapp", "slack", "element", "chat"), "󰭹"),
    (("firefox", "chrom", "brave", "zen"), "󰖟"),
    (("spotify", "music", "mpv", "vlc", "player"), "󰎆"),
    (("steam", "game", "lutris", "heroic"), "󰊴"),
    (("screenshot", "grim", "hyprshot", "satty"), "󰹑"),
    (("update", "dnf", "flatpak", "package"), "󰚰"),
    (("bluetooth", "blue"), "󰂯"),
    (("network", "nm-applet", "wifi"), "󰤨"),
    (("eww", "hypr", "system", "notify-send"), "󰒓"),
]


def run(*cmd, timeout=3):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return p.returncode, p.stdout
    except (OSError, subprocess.SubprocessError):
        return 1, ""


def history():
    """Dunst's history, newest first, or None when dunst isn't running."""
    code, out = run("dunstctl", "history")
    if code != 0:
        return None
    try:
        data = json.loads(out)["data"][0]
    except (ValueError, KeyError, IndexError):
        return None
    items = [{k: v.get("data") for k, v in n.items()} for n in data]
    items = [n for n in items if n.get("appname") not in SKIP_APPS]
    items.sort(key=lambda n: n.get("timestamp", 0), reverse=True)
    return items


def paused():
    return run("dunstctl", "is-paused")[1].strip() == "true"


def now_us():
    # dunst timestamps are g_get_monotonic_time(): microseconds of CLOCK_MONOTONIC
    return int(time.clock_gettime(time.CLOCK_MONOTONIC) * 1_000_000)


def seen(previous=False):
    """When the menu was last opened; previous: the time before that, so the menu
    keeps showing as unread what was new when it opened."""
    try:
        with open(SEEN) as f:
            last, prev = (f.read().split() + ["0", "0"])[:2]
        return int(prev if previous else last)
    except (OSError, ValueError):
        return 0


def clean(text):
    """Plain text: markup tags out, entities decoded, blank lines dropped."""
    text = re.sub(r"<[^>]*>", "", text or "")
    text = html.unescape(text)
    return [l.strip() for l in text.splitlines() if l.strip()]


def wrap(lines):
    out = []
    for line in lines:
        out += textwrap.wrap(line, BODY_WIDTH, break_long_words=True) or [""]
    if len(out) > BODY_LINES:
        out = out[:BODY_LINES]
        out[-1] = out[-1][:BODY_WIDTH - 1].rstrip() + "…"
    return "\n".join(out)


def age(ts, now):
    secs = max(0, (now - ts) // 1_000_000)
    if secs < 60:
        return "now"
    if secs < 3600:
        return f"{secs // 60} min ago"
    if secs < 6 * 3600:
        return f"{secs // 3600} h ago"
    return time.strftime("%H:%M", time.localtime(time.time() - secs))


def icon(app):
    a = (app or "").lower()
    for keys, glyph in ICONS:
        if any(k in a for k in keys):
            return glyph
    return "󰂚"


def app_name(app):
    """evolution-mail-notification -> Evolution mail"""
    name = re.sub(r"[-_.]?notifications?$", "", app or "", flags=re.I)
    name = re.sub(r"[-_]+", " ", name).strip()
    return name[:1].upper() + name[1:] if name.islower() else name


def image(path):
    path = path or ""
    if path.startswith("/") and path != "/dev/null" and os.path.isfile(path):
        return path
    return ""


def status():
    items = history()
    if items is None:
        return {"running": False, "dnd": False, "count": 0, "unread": 0, "more": 0, "items": []}
    now, last = now_us(), seen(previous=True)
    shown = []
    for n in items[:MAX_SHOWN]:
        ts = n.get("timestamp", 0)
        summary = " ".join(clean(n.get("summary")))
        shown.append({
            "id": n.get("id"),
            "app": app_name(n.get("appname")),
            "summary": summary or n.get("appname") or "Notification",
            "body": wrap(clean(n.get("body"))),
            "icon": icon(n.get("appname")),
            "image": image(n.get("icon_path")),
            "age": age(ts, now),
            "unread": ts > last,
            "critical": n.get("urgency") == "CRITICAL",
        })
    return {"running": True, "dnd": paused(), "count": len(items),
            "unread": sum(1 for n in items if n.get("timestamp", 0) > last),
            "more": max(0, len(items) - MAX_SHOWN), "items": shown}


def bar():
    items = history()
    if items is None:
        return {"text": "󰂚", "class": "off"}
    dnd = paused()
    unread = sum(1 for n in items if n.get("timestamp", 0) > seen())
    if dnd:
        return {"text": "󰂛", "class": "dnd"}
    if unread:
        return {"text": f"󰂞 {unread}", "class": "unread"}
    return {"text": "󰂚", "class": "empty" if not items else "read"}


def refresh():
    """Menu and bell up to date now instead of at their next poll."""
    subprocess.run(["eww", "-c", EWW_DIR, "update", f"notif={json.dumps(status(), ensure_ascii=False)}"],
                   capture_output=True, timeout=3)
    run("pkill", f"-RTMIN+{WAYBAR_SIGNAL}", "-x", "waybar")


def main():
    cmd, arg = (sys.argv + ["", ""])[1:3]
    if cmd == "list":
        print(json.dumps(status(), ensure_ascii=False))
    elif cmd == "bar":
        print(json.dumps(bar(), ensure_ascii=False))
    elif cmd == "seen":
        last = seen()
        with open(SEEN, "w") as f:
            f.write(f"{now_us()} {last}")
        run("pkill", f"-RTMIN+{WAYBAR_SIGNAL}", "-x", "waybar")
    elif cmd in ("show", "rm") and arg.isdigit():
        if cmd == "show":
            subprocess.run([os.path.join(EWW_DIR, "scripts", "menu.sh"), "close"])
            run("dunstctl", "history-pop", arg)
        else:
            run("dunstctl", "history-rm", arg)
            refresh()
    elif cmd == "clear":
        run("dunstctl", "history-clear")
        refresh()
    elif cmd == "dnd":
        run("dunstctl", "set-paused", "toggle")
        refresh()
    else:
        print(__doc__.strip().split("\n\n")[1])
        sys.exit(1)


if __name__ == "__main__":
    main()
