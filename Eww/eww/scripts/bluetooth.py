#!/usr/bin/env python3
"""Bluetooth backend for the eww bluetooth menu (BlueZ through bluetoothctl).

  bluetooth.py status          JSON state (defpoll while the menu is open)
  bluetooth.py power           turn the adapter on/off
  bluetooth.py scan            look for new devices for 30 seconds
  bluetooth.py toggle <mac>    connect / disconnect (pairs new devices first)
  bluetooth.py remove <mac>    forget a device
  bluetooth.py settings        open blueman's device manager

Long actions detach, so eww never waits on them; the device being worked on is kept
in $XDG_RUNTIME_DIR/eww-bt-busy to show "Connecting..." in the menu.
"""
import json
import os
import re
import shutil
import subprocess
import sys

RUNTIME = os.environ.get("XDG_RUNTIME_DIR", "/tmp")
BUSY = os.path.join(RUNTIME, "eww-bt-busy")
MAC = re.compile(r"^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$")
MAX_DEVICES = 10  # the menu grows with the list

ICONS = {"audio-headset": "󰋋", "audio-headphones": "󰋋", "audio-card": "󰓃", "input-mouse": "󰍽",
         "input-keyboard": "󰌌", "input-gaming": "󰊴", "input-tablet": "󰓶", "phone": "󰏲",
         "computer": "󰟀", "video-display": "󰍹", "printer": "󰐪"}


def run(*cmd, timeout=5):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout,
                           stdin=subprocess.DEVNULL)
        return p.returncode, p.stdout
    except (OSError, subprocess.SubprocessError):
        return 1, ""


def btctl(*args, timeout=5):
    return run("bluetoothctl", *args, timeout=timeout)


def fields(text):
    out = {}
    for line in text.splitlines():
        k, sep, v = line.strip().partition(": ")
        if sep and k not in out:
            out[k] = v
    return out


def notify(title, body=""):
    run("notify-send", "-a", "Bluetooth", "-i", "bluetooth", title, body)


def read(path):
    try:
        return open(path).read().strip()
    except OSError:
        return ""


def status():
    code, show = btctl("show")
    if code != 0 or "Controller" not in show:
        return {"available": False, "powered": False, "scanning": False, "devices": [], "connected": 0, "busy": "",
                "has_manager": False}
    ctl = fields(show)
    powered = ctl.get("Powered") == "yes"
    devices = []
    if powered:
        _, listing = btctl("devices")
        for line in listing.splitlines():
            parts = line.split(" ", 2)
            if len(parts) < 3 or parts[0] != "Device" or not MAC.match(parts[1]):
                continue
            mac, name = parts[1], parts[2]
            info = fields(btctl("info", mac)[1])
            paired = info.get("Paired") == "yes"
            # Nameless devices found while scanning only show their address: skip them
            if not paired and (name.replace("-", ":").upper() == mac.upper() or "Name" not in info):
                continue
            battery = ""
            m = re.search(r"\((\d+)\)", info.get("Battery Percentage", ""))
            if m:
                battery = m.group(1)
            devices.append({
                "mac": mac,
                "name": info.get("Alias", name),
                "icon": ICONS.get(info.get("Icon", ""), "󰂯"),
                "paired": paired,
                "connected": info.get("Connected") == "yes",
                "battery": battery,
            })
    devices.sort(key=lambda d: (not d["connected"], not d["paired"], d["name"].lower()))
    devices = devices[:MAX_DEVICES]
    return {
        "available": True,
        "powered": powered,
        "scanning": ctl.get("Discovering") == "yes",
        "devices": devices,
        "connected": sum(d["connected"] for d in devices),
        "busy": read(BUSY),
        "has_manager": bool(shutil.which("blueman-manager")),
    }


def detach(*args):
    """Run this script again in the background, so the eww onclick returns at once."""
    subprocess.Popen([sys.executable, os.path.abspath(__file__), *args], stdin=subprocess.DEVNULL,
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)


def do_toggle(mac):
    info = fields(btctl("info", mac)[1])
    name = info.get("Alias", mac)
    with open(BUSY, "w") as f:
        f.write(mac)
    try:
        if info.get("Connected") == "yes":
            btctl("disconnect", mac, timeout=15)
            return
        if info.get("Paired") != "yes":
            code, out = btctl("--timeout", "25", "pair", mac, timeout=30)
            if "Pairing successful" not in out and code != 0:
                notify(f"Could not pair {name}", "Put the device in pairing mode and try again")
                return
            btctl("trust", mac)
        code, out = btctl("--timeout", "20", "connect", mac, timeout=25)
        if "Connection successful" in out or code == 0:
            notify(f"Connected to {name}")
        else:
            notify(f"Could not connect to {name}")
    finally:
        try:
            os.remove(BUSY)
        except OSError:
            pass


def main(argv):
    cmd, args = (argv[0], argv[1:]) if argv else ("", [])
    if cmd == "status":
        print(json.dumps(status()))
    elif cmd == "power":
        if fields(btctl("show")[1]).get("Powered") == "yes":
            btctl("power", "off")
        else:
            run("rfkill", "unblock", "bluetooth")
            btctl("power", "on")
    elif cmd == "scan":
        if fields(btctl("show")[1]).get("Discovering") == "yes":
            btctl("scan", "off")
        else:
            detach("_scan")
    elif cmd == "_scan":
        # The scan only lasts while this bluetoothctl runs
        btctl("--timeout", "30", "scan", "on", timeout=35)
    elif cmd == "toggle" and args and MAC.match(args[0]):
        detach("_toggle", args[0])
    elif cmd == "_toggle":
        do_toggle(args[0])
    elif cmd == "remove" and args and MAC.match(args[0]):
        btctl("remove", args[0])
    elif cmd == "settings" and shutil.which("blueman-manager"):
        subprocess.Popen(["blueman-manager"], start_new_session=True,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    else:
        print(__doc__.strip())
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
