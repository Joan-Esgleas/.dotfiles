#!/usr/bin/env python3
"""Network backend for the eww network menu (NetworkManager through nmcli).

  network.py status               JSON state (defpoll while the menu is open)
  network.py wifi-toggle          turn the Wi-Fi radio on/off
  network.py rescan               look for networks again
  network.py connect <bssid>      connect to a saved or open network
  network.py connect-pass <bssid> connect with the password read from stdin
  network.py disconnect <device>  disconnect a device
  network.py forget <bssid>       delete the saved connection of that network
  network.py settings             open the connection editor

Long actions detach, so eww never waits on them; the network being joined is kept
in $XDG_RUNTIME_DIR/eww-net-busy to show "Connecting..." in the menu.
"""
import json
import os
import re
import shutil
import subprocess
import sys

BUSY = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "eww-net-busy")
BSSID = re.compile(r"^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$")
DEVICE = re.compile(r"^[A-Za-z0-9._-]+$")
MAX_NETWORKS = 8  # the menu grows with the list


def run(*cmd, stdin=None, timeout=10):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, input=stdin)
        return p.returncode, p.stdout, p.stderr
    except (OSError, subprocess.SubprocessError) as e:
        return 1, "", str(e)


def nm(*fields_and_cmd):
    """nmcli terse output split into fields (handles the \\: escapes)."""
    _, out, _ = run("nmcli", "-t", *fields_and_cmd)
    rows = []
    for line in out.splitlines():
        fields, cur, i = [], "", 0
        while i < len(line):
            c = line[i]
            if c == "\\" and i + 1 < len(line):
                cur += line[i + 1]
                i += 2
                continue
            if c == ":":
                fields.append(cur)
                cur = ""
            else:
                cur += c
            i += 1
        fields.append(cur)
        rows.append(fields)
    return rows


def notify(title, body=""):
    run("notify-send", "-a", "Network", "-i", "network-wireless", title, body)


def signal_icon(s):
    return ["󰤯", "󰤟", "󰤢", "󰤥", "󰤨"][min(4, s // 20)]


def known_wifi():
    return {r[0] for r in nm("-f", "NAME,TYPE", "connection", "show") if len(r) >= 2 and r[1] == "802-11-wireless"}


def wifi_list():
    known = known_wifi()
    nets = {}
    for r in nm("-f", "IN-USE,BSSID,SSID,SIGNAL,SECURITY", "device", "wifi", "list", "--rescan", "no"):
        if len(r) < 5 or not r[2]:
            continue  # hidden networks have no SSID
        in_use, bssid, ssid, sig, sec = r[:5]
        sig = int(sig or 0)
        secure = sec not in ("", "--")
        net = {"bssid": bssid, "ssid": ssid, "signal": sig, "icon": signal_icon(sig),
               "secure": secure, "active": in_use == "*", "known": ssid in known}
        net["needs_password"] = secure and not net["known"]
        old = nets.get(ssid)
        # One row per SSID: the access point in use, else the strongest
        if old is None or net["active"] or (not old["active"] and sig > old["signal"]):
            nets[ssid] = net
    nets = sorted(nets.values(), key=lambda n: (not n["active"], not n["known"], -n["signal"]))
    return nets[:MAX_NETWORKS]


def netmask(prefix):
    try:
        bits = (0xFFFFFFFF << (32 - int(prefix))) & 0xFFFFFFFF
    except ValueError:
        return ""
    return ".".join(str((bits >> s) & 255) for s in (24, 16, 8, 0))


def wifi_dbm(dev):
    """Signal level in dBm from the kernel (what Waybar's tooltip shows)."""
    try:
        for line in open("/proc/net/wireless").read().splitlines()[2:]:
            name, _, rest = line.partition(":")
            if name.strip() == dev:
                return str(int(float(rest.split()[2])))
    except (OSError, ValueError, IndexError):
        pass
    return ""


def details(dev, kind, net=None):
    """The same information as the network tooltip in Waybar, for one connected device."""
    info = {}
    for f in nm("-f", "GENERAL.CONNECTION,IP4.ADDRESS,IP4.GATEWAY", "device", "show", dev):
        if len(f) >= 2:
            info.setdefault(f[0].split("[")[0], f[1])
    addr = info.get("IP4.ADDRESS", "")
    ip, _, prefix = addr.partition("/")
    rows = []
    if kind == "wifi" and net:
        dbm = wifi_dbm(dev)
        freq = ""
        for r in nm("-f", "IN-USE,FREQ", "device", "wifi", "list", "ifname", dev, "--rescan", "no"):
            if len(r) >= 2 and r[0] == "*":
                freq = r[1]
                break
        rows += [{"k": "Network", "v": net["ssid"]},
                 {"k": "Signal", "v": f"{dbm} dBm ({net['signal']}%)" if dbm else f"{net['signal']}%"},
                 {"k": "Frequency", "v": freq}]
    rows += [{"k": "Interface", "v": dev},
             {"k": "IP", "v": addr},
             {"k": "Gateway", "v": info.get("IP4.GATEWAY", "")},
             {"k": "Netmask", "v": netmask(prefix) if prefix else ""}]
    return {
        "title": info.get("GENERAL.CONNECTION", dev),
        "icon": "󰖩" if kind == "wifi" else "󰈀",
        "rows": [r for r in rows if r["v"] and r["v"] != "--"],
    }


def status():
    wifi_dev, wired = "", []
    for r in nm("-f", "DEVICE,TYPE,STATE,CONNECTION", "device"):
        if len(r) < 4:
            continue
        dev, typ, st, con = r[:4]
        if typ == "wifi" and not wifi_dev:
            wifi_dev = dev
        elif typ == "ethernet":
            ip = ""
            if st == "connected":
                for f in nm("-f", "IP4.ADDRESS", "device", "show", dev):
                    if len(f) >= 2 and f[1]:
                        ip = f[1]
                        break
            wired.append({"device": dev, "connection": con, "connected": st == "connected",
                          "state": st, "ip": ip})
    radio = nm("-f", "WIFI", "radio")
    wifi_on = bool(radio) and radio[0][0] == "enabled"
    nets = wifi_list() if wifi_dev and wifi_on else []
    active = next((n for n in nets if n["active"]), None)
    try:
        busy = open(BUSY).read().strip()
    except OSError:
        busy = ""
    online = any(w["connected"] for w in wired) or active is not None
    info = [details(w["device"], "ethernet") for w in wired if w["connected"]]
    if active:
        info.insert(0, details(wifi_dev, "wifi", active))
    return {
        "online": online,
        "wifi_device": wifi_dev,
        "wifi_on": wifi_on,
        "wifi_active": active["ssid"] if active else "",
        "networks": nets,
        "wired": wired,
        "details": info,
        "wired_down": [w for w in wired if not w["connected"]],
        "busy": busy,
        "has_editor": bool(shutil.which("nm-connection-editor")),
    }


def find(bssid):
    for r in nm("-f", "BSSID,SSID,SECURITY", "device", "wifi", "list", "--rescan", "no"):
        if len(r) >= 3 and r[0].upper() == bssid.upper():
            return r[1], r[2] not in ("", "--")
    return None, False


def detach(*args, stdin=None):
    """Run this script again in the background, so the eww onclick returns at once."""
    p = subprocess.Popen([sys.executable, os.path.abspath(__file__), *args], stdin=subprocess.PIPE,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True,
                         text=True)
    if stdin is not None:
        p.stdin.write(stdin)
    p.stdin.close()


def do_connect(bssid, password=None):
    ssid, secure = find(bssid)
    if ssid is None:
        notify("Network not found", "Rescan and try again")
        return
    with open(BUSY, "w") as f:
        f.write(bssid)
    try:
        known = ssid in known_wifi()
        if known and password is None:
            code, _, err = run("nmcli", "connection", "up", "id", ssid, timeout=60)
        else:
            cmd = ["nmcli", "device", "wifi", "connect", bssid]
            if password is not None:
                cmd += ["password", password]
            code, _, err = run(*cmd, timeout=60)
            # A failed first attempt (wrong password) leaves a broken profile behind
            if code != 0 and not known and ssid in known_wifi():
                run("nmcli", "connection", "delete", "id", ssid)
        if code == 0:
            notify(f"Connected to {ssid}")
        else:
            notify(f"Could not connect to {ssid}", err.strip().splitlines()[-1] if err.strip() else "")
    finally:
        try:
            os.remove(BUSY)
        except OSError:
            pass


def main(argv):
    cmd, args = (argv[0], argv[1:]) if argv else ("", [])
    if cmd == "status":
        print(json.dumps(status()))
    elif cmd == "wifi-toggle":
        radio = nm("-f", "WIFI", "radio")
        run("nmcli", "radio", "wifi", "off" if radio and radio[0][0] == "enabled" else "on")
    elif cmd == "rescan":
        detach("_rescan")
    elif cmd == "_rescan":
        run("nmcli", "device", "wifi", "rescan", timeout=30)
    elif cmd == "connect" and args and BSSID.match(args[0]):
        detach("_connect", args[0])
    elif cmd == "connect-pass" and args and BSSID.match(args[0]):
        password = sys.stdin.readline().rstrip("\n")
        if password:
            detach("_connect", args[0], "--stdin", stdin=password + "\n")
    elif cmd == "_connect":
        password = sys.stdin.readline().rstrip("\n") if "--stdin" in args else None
        do_connect(args[0], password)
    elif cmd == "disconnect" and args and DEVICE.match(args[0]):
        detach("_disconnect", args[0])
    elif cmd == "_disconnect":
        run("nmcli", "device", "disconnect", args[0], timeout=30)
    elif cmd == "forget" and args and BSSID.match(args[0]):
        ssid, _ = find(args[0])
        if ssid and ssid in known_wifi():
            run("nmcli", "connection", "delete", "id", ssid)
    elif cmd == "settings":
        editor = shutil.which("nm-connection-editor")
        # Without the editor: nmtui in the default terminal (see setup.sh, Hyprland)
        target = [editor] if editor else ["xdg-terminal-exec", "nmtui"]
        subprocess.Popen(target, start_new_session=True,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    else:
        print(__doc__.strip())
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
