#!/usr/bin/env python3
"""Screen brightness for the power menu.

  brightness.py list            JSON: the screens and their brightness (from the cache, fast)
  brightness.py set <id> <0-100>
  brightness.py refresh         look for screens again and read their brightness

Two kinds of screens:
  backlight  laptop panels, through brightnessctl (/sys/class/backlight). brightnessctl
             goes through systemd-logind, so no root or video group is needed. Read
             live every time, so the brightness keys show up in the slider.
  ddc        external monitors, through ddcutil (DDC/CI, VCP code 10). Needs the
             i2c-dev kernel module (setup.sh loads it at boot) and DDC/CI turned on
             in the monitor's own menu.

ddcutil is slow (a few hundred ms per call), so the monitors are cached in
$XDG_RUNTIME_DIR/qs-brightness.json and a single background worker applies the
newest value while a slider is dragged.
"""
import fcntl
import json
import os
import re
import shutil
import subprocess
import sys
import time

RUNTIME = os.environ.get("XDG_RUNTIME_DIR", "/tmp")
CACHE = os.path.join(RUNTIME, "qs-brightness.json")
LOCK = os.path.join(RUNTIME, "qs-brightness.lock")
TARGETS = os.path.join(RUNTIME, "qs-brightness-targets.json")
REFRESH_AFTER = 15          # seconds: re-read the monitors (their own buttons change it too)
SAFE_ID = re.compile(r"^(bl|ddc)-[A-Za-z0-9_.:-]+$")
DDC_FAST = ["--noverify", "--sleep-multiplier", "0.4"]


def run(*cmd, timeout=10):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout,
                           stdin=subprocess.DEVNULL)
        return p.returncode, p.stdout
    except (OSError, subprocess.SubprocessError):
        return 1, ""


def read_json(path, default):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def write_json(path, data):
    tmp = f"{path}.{os.getpid()}"
    with open(tmp, "w") as f:
        json.dump(data, f)
    os.replace(tmp, path)


# ---------- Laptop backlight ----------

BACKLIGHT_TYPES = {"firmware": 0, "platform": 1, "raw": 2}   # the order systemd prefers
SYSFS = os.environ.get("EWW_BACKLIGHT_SYSFS", "/sys/class/backlight")   # overridable for tests


def panel_connectors():
    """Laptop panel outputs in Hyprland or Sway (eDP-1...), to name the backlight."""
    panels = ("eDP", "LVDS", "DSI")
    if os.environ.get("SWAYSOCK") and not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        _, text = run("swaymsg", "-r", "-t", "get_outputs")
        try:
            names = [o.get("name", "") for o in json.loads(text)]
        except ValueError:
            names = []
        return [n for n in names if n.startswith(panels)]
    _, text = run("hyprctl", "monitors", "all")
    return [line.split()[1] for line in text.splitlines()
            if line.startswith("Monitor ") and line.split()[1].startswith(panels)]


def backlights():
    out = []
    if not shutil.which("brightnessctl"):
        return out
    _, text = run("brightnessctl", "-m", "-c", "backlight", "info")
    for line in text.splitlines():
        # amdgpu_bl0,backlight,128,50%,255
        parts = line.split(",")
        if len(parts) >= 5 and parts[1] == "backlight":
            try:
                kind = open(f"{SYSFS}/{parts[0]}/type").read().strip()
            except OSError:
                kind = "raw"
            out.append({"id": f"bl-{parts[0]}", "kind": "backlight", "device": parts[0],
                        "type": BACKLIGHT_TYPES.get(kind, 3),
                        "value": int(parts[3].rstrip("%") or 0)})
    if not out:
        return out
    # One panel often shows up twice (acpi_video0 + amdgpu_bl0): keep the preferred one
    best = min(b["type"] for b in out)
    out = [b for b in out if b["type"] == best]
    panels = panel_connectors()
    for i, b in enumerate(out):
        conn = panels[i] if i < len(panels) else ""
        b["name"] = f"Built-in screen ({conn})" if conn else "Built-in screen"
    return out


# ---------- External monitors (DDC/CI) ----------

def ddc_monitors():
    if not shutil.which("ddcutil"):
        return []
    _, text = run("ddcutil", "detect", "--terse", timeout=30)
    out, cur = [], None
    for line in text.splitlines():
        if line.startswith("Display "):
            cur = {}
            out.append(cur)
        elif line.startswith("Invalid display"):
            cur = None
        elif cur is not None and ":" in line:
            k, _, v = line.strip().partition(":")
            cur[k.strip()] = v.strip()
    monitors = []
    for d in out:
        m = re.search(r"i2c-(\d+)", d.get("I2C bus", ""))
        if not m:
            continue
        bus = m.group(1)
        connector = re.sub(r"^card\d+-", "", d.get("DRM connector", ""))
        model = d.get("Monitor", "").split(":")
        name = model[1] if len(model) > 1 and model[1] else connector or f"Monitor {bus}"
        monitors.append({"id": f"ddc-{bus}", "name": f"{name} ({connector})" if connector else name,
                         "kind": "ddc", "bus": bus, "value": ddc_get(bus)})
    return [m for m in monitors if m["value"] is not None]


def ddc_get(bus):
    _, text = run("ddcutil", "--bus", bus, *DDC_FAST, "getvcp", "10", "--terse")
    m = re.search(r"VCP 10 C (\d+) (\d+)", text)   # "VCP 10 C <current> <max>"
    if not m:
        return None
    cur, mx = int(m.group(1)), int(m.group(2)) or 100
    return round(cur * 100 / mx)


# ---------- Cache, worker ----------

def try_lock():
    f = open(LOCK, "w")
    try:
        fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
        return f
    except OSError:
        f.close()
        return None


def refresh():
    lock = try_lock()
    if not lock:
        return  # the worker is busy setting a value: the cache is up to date
    try:
        screens = ddc_monitors()
        write_json(CACHE, {"time": time.time(), "screens": screens,
                           "has_ddcutil": bool(shutil.which("ddcutil")),
                           "has_i2c": any(n.startswith("i2c-") for n in os.listdir("/dev"))})
    finally:
        lock.close()


def detach(*args):
    subprocess.Popen([sys.executable, os.path.abspath(__file__), *args],
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                     stderr=subprocess.DEVNULL, start_new_session=True)


def listing():
    data = read_json(CACHE, None)
    if data is None or time.time() - data.get("time", 0) > REFRESH_AFTER:
        detach("refresh")   # the next poll shows the new values
    data = data or {"screens": [], "has_ddcutil": bool(shutil.which("ddcutil")), "has_i2c": False}
    screens = backlights() + data.get("screens", [])   # laptop panel: live
    return {"screens": [{k: s[k] for k in ("id", "name", "kind", "value")} for s in screens],
            "loading": not os.path.exists(CACHE) and not screens,
            "laptop": any(s["kind"] == "backlight" for s in screens),
            "has_ddcutil": data.get("has_ddcutil", False),
            "has_i2c": data.get("has_i2c", False)}


def set_value(screen_id, value):
    value = max(1, min(100, int(float(value))))   # 0 turns some panels fully off
    if screen_id.startswith("bl-"):
        device = screen_id[3:]
        if any(b["device"] == device for b in backlights()):
            run("brightnessctl", "-q", "-d", device, "set", f"{value}%")
        return
    data = read_json(CACHE, {"screens": []})
    screen = next((s for s in data["screens"] if s["id"] == screen_id), None)
    if not screen:
        return
    screen["value"] = value
    write_json(CACHE, {**data, "time": time.time()})   # the slider stays where it was left
    targets = read_json(TARGETS, {})
    targets[screen["bus"]] = value
    write_json(TARGETS, targets)
    detach("_worker")


def worker():
    """Apply the newest value of every monitor until nothing changes for a moment."""
    lock = try_lock()
    if not lock:
        return  # another worker is running and will see the new target
    applied, idle = {}, 0
    try:
        while idle < 3:
            targets = read_json(TARGETS, {})
            todo = {b: v for b, v in targets.items() if applied.get(b) != v}
            if not todo:
                idle += 1
                time.sleep(0.15)
                continue
            idle = 0
            for bus, value in todo.items():
                run("ddcutil", "--bus", bus, *DDC_FAST, "setvcp", "10", str(value))
                applied[bus] = value
    finally:
        lock.close()


def main(argv):
    cmd = argv[0] if argv else ""
    if cmd == "list":
        print(json.dumps(listing()))
    elif cmd == "set" and len(argv) == 3 and SAFE_ID.match(argv[1]):
        set_value(argv[1], argv[2])
    elif cmd == "refresh":
        refresh()
    elif cmd == "_worker":
        worker()
    else:
        print(__doc__.strip())
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
