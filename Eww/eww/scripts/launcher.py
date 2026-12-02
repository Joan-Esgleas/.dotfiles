#!/usr/bin/env python3
"""App launcher (eww launcher_menu, SUPER+SPACE).

  launcher.py list              JSON results for an empty search (most used first)
  launcher.py search            read the search text from stdin, update the results in eww
  launcher.py launch <key>      open app <key> (its number in the app cache)
  launcher.py launch-first      read the search text from stdin, open the best result (Enter)

Apps come from the .desktop files in the XDG data dirs; the list is cached in
~/.cache/eww/launcher-apps.json and rebuilt when one of those folders changes.
Each launch is counted (launcher-usage.json) to sort often used apps first.
Apps are started by Hyprland (hyprctl dispatch), so they get its environment and rules.
"""
import json
import os
import re
import subprocess
import sys

CACHE_DIR = os.path.expanduser("~/.cache/eww")
APPS_CACHE = os.path.join(CACHE_DIR, "launcher-apps.json")
USAGE = os.path.join(CACHE_DIR, "launcher-usage.json")
MAX_RESULTS = 30
SAFE_ID = re.compile(r"^[A-Za-z0-9._@+-]+$")
DESKTOP = {"hyprland", "Hyprland"}


def app_dirs():
    data_home = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    data_dirs = os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"
    seen, out = set(), []
    for d in [data_home] + data_dirs.split(":"):
        p = os.path.join(d, "applications")
        if d and p not in seen and os.path.isdir(p):
            seen.add(p)
            out.append(p)
    return out


def signature(dirs):
    sig = []
    for d in dirs:
        for root, subdirs, _ in os.walk(d):
            try:
                sig.append(f"{root}:{os.stat(root).st_mtime_ns}")
            except OSError:
                pass
    return "|".join(sig)


def parse_desktop(path):
    entry, section = {}, None
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                line = line.strip()
                if line.startswith("["):
                    section = line
                    continue
                if section != "[Desktop Entry]" or "=" not in line or line.startswith("#"):
                    continue
                k, _, v = line.partition("=")
                entry.setdefault(k.strip(), v.strip())
    except OSError:
        return None
    return entry


def icon_resolver():
    """Icon names GTK (Papirus) knows, so missing ones fall back to a generic icon."""
    try:
        import gi
        gi.require_version("Gtk", "3.0")
        from gi.repository import Gtk
        theme = Gtk.IconTheme.get_default()
        return theme.has_icon if theme else (lambda _: True)
    except Exception:
        return lambda _: True


def build_cache():
    dirs = app_dirs()
    has_icon = icon_resolver()
    apps, ids = [], set()
    # Earlier dirs win (~/.local/share overrides /usr/share)
    for d in dirs:
        for root, _, files in os.walk(d):
            for fn in sorted(files):
                if not fn.endswith(".desktop"):
                    continue
                path = os.path.join(root, fn)
                app_id = os.path.relpath(path, d)[:-8].replace("/", "-")
                if app_id in ids:
                    continue
                ids.add(app_id)
                e = parse_desktop(path)
                if not e or e.get("Type") != "Application" or not e.get("Name"):
                    continue
                if e.get("NoDisplay") == "true" or e.get("Hidden") == "true":
                    continue
                only = set(filter(None, e.get("OnlyShowIn", "").split(";")))
                never = set(filter(None, e.get("NotShowIn", "").split(";")))
                if (only and not only & DESKTOP) or never & DESKTOP:
                    continue
                icon = e.get("Icon", "")
                icon_path = icon if icon.startswith("/") and os.path.isfile(icon) else ""
                if not icon_path and (not icon or not has_icon(icon)):
                    icon = "application-x-executable"
                exe = os.path.basename(e.get("Exec", "").split(" ")[0])
                apps.append({
                    "id": app_id,
                    "path": path,
                    "name": e["Name"],
                    "comment": e.get("GenericName") or e.get("Comment", ""),
                    "search": " ".join([e.get("GenericName", ""), e.get("Comment", ""),
                                        e.get("Keywords", "").replace(";", " "), exe]).lower(),
                    "icon": "" if icon_path else icon,
                    "icon_path": icon_path,
                })
    apps.sort(key=lambda a: a["name"].lower())
    for i, a in enumerate(apps):
        a["key"] = i
    os.makedirs(CACHE_DIR, exist_ok=True)
    tmp = f"{APPS_CACHE}.{os.getpid()}"
    with open(tmp, "w") as f:
        json.dump({"signature": signature(dirs), "apps": apps}, f)
    os.replace(tmp, APPS_CACHE)
    return apps


def load_apps(rebuild_if_stale=True):
    try:
        with open(APPS_CACHE) as f:
            data = json.load(f)
        if not rebuild_if_stale or data.get("signature") == signature(app_dirs()):
            return data["apps"]
    except (OSError, ValueError, KeyError):
        pass
    return build_cache()


def load_usage():
    try:
        with open(USAGE) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def subsequence(q, s):
    it = iter(s)
    return all(c in it for c in q)


def score(app, q, uses):
    name = app["name"].lower()
    if name == q:
        s = 100
    elif name.startswith(q):
        s = 80
    elif any(w.startswith(q) for w in re.split(r"[\s\-_.]+", name)):
        s = 60
    elif q in name:
        s = 40
    elif q in app["search"]:
        s = 20
    elif len(q) > 1 and subsequence(q, name):
        s = 10
    else:
        return 0
    return s + min(uses, 15)


def results(query, apps=None):
    apps = apps if apps is not None else load_apps(rebuild_if_stale=False)
    usage = load_usage()
    q = query.strip().lower()
    if q:
        scored = [(score(a, q, usage.get(a["id"], 0)), a) for a in apps]
        ranked = [a for s, a in sorted(scored, key=lambda x: (-x[0], x[1]["name"].lower())) if s > 0]
    else:
        ranked = sorted(apps, key=lambda a: (-usage.get(a["id"], 0), a["name"].lower()))
    out = []
    for a in ranked[:MAX_RESULTS]:
        out.append({k: a[k] for k in ("key", "name", "comment", "icon", "icon_path")})
    return out


def eww(*args):
    subprocess.run(["eww", *args], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def close_menu():
    menu = os.path.join(os.path.dirname(os.path.abspath(__file__)), "menu.sh")
    subprocess.run([menu, "close"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def launch(app):
    usage = load_usage()
    usage[app["id"]] = usage.get(app["id"], 0) + 1
    try:
        os.makedirs(CACHE_DIR, exist_ok=True)
        with open(USAGE, "w") as f:
            json.dump(usage, f)
    except OSError:
        pass
    close_menu()
    # gtk-launch handles the Exec field codes and Terminal=true apps (xdg-terminal-exec)
    if SAFE_ID.match(app["id"]):
        subprocess.run(["hyprctl", "dispatch", f'hl.dsp.exec_cmd("gtk-launch {app["id"]}")'],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    else:
        subprocess.Popen(["gtk-launch", app["id"]], start_new_session=True,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def main(argv):
    cmd = argv[0] if argv else ""
    if cmd == "list":
        print(json.dumps(results("", load_apps())))
    elif cmd == "search":
        query = sys.stdin.readline().rstrip("\n")
        eww("update", "launcher_apps=" + json.dumps(results(query)))
    elif cmd == "launch" and len(argv) > 1 and argv[1].isdigit():
        apps = load_apps(rebuild_if_stale=False)
        key = int(argv[1])
        if 0 <= key < len(apps):
            launch(apps[key])
    elif cmd == "launch-first":
        query = sys.stdin.readline().rstrip("\n")
        apps = load_apps(rebuild_if_stale=False)
        best = results(query, apps)
        if best:
            launch(apps[best[0]["key"]])
    else:
        print(__doc__.strip())
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
