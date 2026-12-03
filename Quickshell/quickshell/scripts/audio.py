#!/usr/bin/env python3
"""Audio backend for the audio menu (PipeWire through pactl, media through playerctl).

  audio.py listen                 JSON state on every change (deflisten)
  audio.py sink-volume <0-100>    volume of the default output
  audio.py source-volume <0-100>  volume of the default input
  audio.py sink-mute | source-mute
  audio.py set-sink <index>       make that output the default
  audio.py set-source <index>     make that input the default
  audio.py stream-volume <index> <0-100>
  audio.py stream-mute <index>
  audio.py player <name> <play-pause|next|previous>
  audio.py positions              JSON {player: position and length} every second while the
                                  audio menu is open (deflisten, for the seek bars)
  audio.py player-seek <name> <seconds>
"""
import json
import os
import re
import subprocess
import sys
import threading
import time
from urllib.parse import unquote


def run(*cmd):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=3).stdout
    except (OSError, subprocess.SubprocessError):
        return ""


def pactl_json(*what):
    try:
        return json.loads(run("pactl", "-f", "json", *what) or "[]")
    except json.JSONDecodeError:
        return []


def percent(volume):
    """Volume of the first channel, as an int percent."""
    for chan in (volume or {}).values():
        try:
            return int(chan["value_percent"].rstrip("%"))
        except (KeyError, ValueError):
            pass
    return 0


def devices(kind, default_name):
    out = []
    for d in pactl_json("list", kind):
        # Skip the monitor sources of every output: they aren't microphones
        if kind == "sources" and (d.get("properties", {}).get("device.class") == "monitor"
                                  or d.get("name", "").endswith(".monitor")):
            continue
        out.append({
            "index": d["index"],
            "desc": d.get("description") or d.get("name", "?"),
            "default": d.get("name") == default_name,
            "volume": percent(d.get("volume")),
            "muted": d.get("mute", False),
        })
    return out


STREAM_ICONS = {"firefox": "󰈹", "chromium": "", "spotify": "󰓇", "discord": "󰙯",
                "vesktop": "󰙯", "mpv": "", "vlc": "󰕼", "steam": "󰓓"}


def streams():
    out = []
    for s in pactl_json("list", "sink-inputs"):
        props = s.get("properties", {})
        app = props.get("application.name") or props.get("application.process.binary") or "Unknown"
        if props.get("media.role") == "event" or app.lower() in ("speech-dispatcher",):
            continue
        key = (props.get("application.process.binary") or app).lower()
        icon = next((v for k, v in STREAM_ICONS.items() if k in key), "󰎆")
        out.append({
            "index": s["index"],
            "app": app,
            "title": props.get("media.name", ""),
            "icon": icon,
            "volume": percent(s.get("volume")),
            "muted": s.get("mute", False),
        })
    return out


SAFE_PLAYER = re.compile(r"^[A-Za-z0-9._-]+$")
# The mpv of YouTube Music (scripts/ytm.py) plays from its local stream server:
# it has its own card in the audio menu (widgets/music.yuck), so it isn't listed here
YTM_STREAM = re.compile(r"^http://127\.0\.0\.1:\d+/stream/")


def players():
    fmt = ("{{playerName}}\x1f{{status}}\x1f{{xesam:artist}}\x1f{{xesam:title}}\x1f{{mpris:artUrl}}"
           "\x1f{{xesam:url}}")
    out = []
    names = [n for n in run("playerctl", "-l").split() if SAFE_PLAYER.match(n)]
    for name in names:
        line = run("playerctl", "-p", name, "metadata", "--format", fmt).strip("\n")
        parts = line.split("\x1f")
        if len(parts) != 6:
            continue
        _, status, artist, title, art, url = parts
        if (not title and not artist) or YTM_STREAM.match(url):
            continue
        art = unquote(art[7:]) if art.startswith("file://") else ""
        out.append({
            "name": name,
            "label": name.split(".")[0].capitalize(),
            "status": status,
            "playing": status == "Playing",
            "artist": artist,
            "title": title,
            "art": art,
        })
    # The visualizer sits on top of the card that is playing (the first one, if several)
    for i, p in enumerate(out):
        p["first"] = i == 0
        p["viz"] = p is next((q for q in out if q["playing"]), None)
    return out


# the shell creates it while the audio menu is open (cava.py uses it too)
MENU_OPEN = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "qs-audio-open")


def fmt_time(s):
    s = int(s)
    return f"{s // 3600}:{s % 3600 // 60:02d}:{s % 60:02d}" if s >= 3600 else f"{s // 60}:{s % 60:02d}"


def positions():
    """Apart from the rest of the state: positions change every second, and a change in
    audio.players would make the menu rebuild the player cards (a seek bar being dragged would go away)."""
    fmt = "{{playerInstance}}\x1f{{position}}\x1f{{mpris:length}}"   # the name playerctl -l gives
    print("{}", flush=True)
    last = "{}"
    while True:
        if os.path.exists(MENU_OPEN):
            out = {}
            for line in run("playerctl", "-a", "metadata", "--format", fmt).splitlines():
                parts = line.split("\x1f")
                if len(parts) != 3 or not SAFE_PLAYER.match(parts[0]):
                    continue
                try:  # microseconds; no length for live streams
                    pos, length = int(parts[1] or 0) // 1000000, int(float(parts[2] or 0)) // 1000000
                except ValueError:
                    continue
                out[parts[0]] = {"pos": min(pos, length), "len": length,
                                 "pos_str": fmt_time(min(pos, length)), "len_str": fmt_time(length)}
            line = json.dumps(out)
            if line != last:
                print(line, flush=True)
                last = line
        time.sleep(1)


def state():
    info = {}
    for line in run("pactl", "info").splitlines():
        k, _, v = line.partition(":")
        info[k.strip()] = v.strip()
    sinks = devices("sinks", info.get("Default Sink"))
    sources = devices("sources", info.get("Default Source"))
    sink = next((d for d in sinks if d["default"]), {"volume": 0, "muted": True, "desc": "No output"})
    source = next((d for d in sources if d["default"]), {"volume": 0, "muted": True, "desc": "No input"})
    plist = players()
    return {
        "sink": sink, "source": source,
        "sinks": sinks, "sources": sources,
        "streams": streams(), "players": plist,
        "playing_any": any(p["playing"] for p in plist),
    }


def listen():
    dirty = threading.Event()
    dirty.set()

    def watch(cmd):
        while True:
            try:
                p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
                for _ in p.stdout:
                    dirty.set()
            except OSError:
                pass
            time.sleep(2)  # the command died (e.g. pipewire restart): start it again

    def heartbeat():  # players can appear without a metadata change
        while True:
            time.sleep(5)
            dirty.set()

    threading.Thread(target=watch, args=(["pactl", "subscribe"],), daemon=True).start()
    threading.Thread(target=watch, args=(["playerctl", "-a", "--follow", "metadata", "--format",
                                          "{{playerName}}{{status}}{{title}}"],), daemon=True).start()
    threading.Thread(target=heartbeat, daemon=True).start()

    last = None
    while True:
        dirty.wait()
        time.sleep(0.05)  # events come in bursts: answer once per burst
        dirty.clear()
        out = json.dumps(state())
        if out != last:
            print(out, flush=True)
            last = out


def clamp(v):
    return str(max(0, min(100, int(float(v))))) + "%"


def main(argv):
    if not argv:
        print(__doc__.strip())
        return 1
    cmd, args = argv[0], argv[1:]
    if cmd == "listen":
        listen()
    elif cmd == "sink-volume":
        run("pactl", "set-sink-volume", "@DEFAULT_SINK@", clamp(args[0]))
    elif cmd == "source-volume":
        run("pactl", "set-source-volume", "@DEFAULT_SOURCE@", clamp(args[0]))
    elif cmd == "sink-mute":
        run("pactl", "set-sink-mute", "@DEFAULT_SINK@", "toggle")
    elif cmd == "source-mute":
        run("pactl", "set-source-mute", "@DEFAULT_SOURCE@", "toggle")
    elif cmd == "set-sink":
        run("pactl", "set-default-sink", str(int(args[0])))
    elif cmd == "set-source":
        run("pactl", "set-default-source", str(int(args[0])))
    elif cmd == "stream-volume":
        run("pactl", "set-sink-input-volume", str(int(args[0])), clamp(args[1]))
    elif cmd == "stream-mute":
        run("pactl", "set-sink-input-mute", str(int(args[0])), "toggle")
    elif cmd == "player" and SAFE_PLAYER.match(args[0]) and args[1] in ("play-pause", "next", "previous"):
        run("playerctl", "-p", args[0], args[1])
    elif cmd == "positions":
        positions()
    elif cmd == "player-seek" and len(args) == 2 and SAFE_PLAYER.match(args[0]):
        run("playerctl", "-p", args[0], "position", str(max(0, int(float(args[1])))))
    elif cmd == "dump":
        print(json.dumps(state(), indent=2))
    else:
        print(__doc__.strip())
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
