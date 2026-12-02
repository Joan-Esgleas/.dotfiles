#!/usr/bin/env python3
"""Audio visualizer for the eww audio menu (cava).

  cava.py listen     JSON list of bar heights (0-100) per frame (deflisten)

cava only runs while the audio menu is open: menu.sh creates $XDG_RUNTIME_DIR/eww-cava-on
when it opens the menu and deletes it when the menu closes. cava buffers its output
when it writes to a pipe, so it gets a pseudo-terminal instead.
"""
import json
import os
import pty
import select
import shutil
import subprocess
import sys
import time

RUNTIME = os.environ.get("XDG_RUNTIME_DIR", "/tmp")
FLAG = os.path.join(RUNTIME, "eww-cava-on")
CONFIG = os.path.join(RUNTIME, "eww-cava.conf")
BARS = 32  # same number of bars as in widgets/audio.yuck

CAVA_CONFIG = f"""
[general]
bars = {BARS}
framerate = 30
[input]
method = pipewire
source = auto
[output]
method = raw
channels = mono
raw_target = /dev/stdout
data_format = ascii
ascii_max_range = 100
bar_delimiter = 59
frame_delimiter = 10
[smoothing]
noise_reduction = 77
"""

SILENT = json.dumps([2] * BARS)


def emit(line):
    print(line, flush=True)


def run_cava():
    """Run cava while the flag exists; print each frame."""
    with open(CONFIG, "w") as f:
        f.write(CAVA_CONFIG)
    master, slave = pty.openpty()
    proc = subprocess.Popen(["cava", "-p", CONFIG], stdout=slave, stderr=subprocess.DEVNULL,
                            stdin=subprocess.DEVNULL)
    os.close(slave)
    buf, last = b"", None
    try:
        while os.path.exists(FLAG) and proc.poll() is None:
            ready, _, _ = select.select([master], [], [], 0.3)
            if not ready:
                continue
            try:
                buf += os.read(master, 4096)
            except OSError:
                break
            *lines, buf = buf.split(b"\n")
            if not lines:
                continue
            # Only the newest frame matters
            values = [v for v in lines[-1].strip().decode(errors="ignore").split(";") if v]
            if len(values) != BARS:
                continue
            # Never 0: GTK hides the fill of an empty progress bar and it draws wider
            out = json.dumps([max(2, min(100, int(v))) for v in values if v.isdigit()])
            if out != last:
                emit(out)
                last = out
    finally:
        proc.kill()
        proc.wait()
        os.close(master)
    emit(SILENT)


def listen():
    emit(SILENT)
    if not shutil.which("cava"):
        while True:  # nothing to show, but keep the deflisten alive
            time.sleep(3600)
    while True:
        if os.path.exists(FLAG):
            run_cava()
        time.sleep(0.25)


if __name__ == "__main__":
    if sys.argv[1:] == ["listen"]:
        listen()
    else:
        print(__doc__.strip())
        sys.exit(1)
