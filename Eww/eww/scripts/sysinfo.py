#!/usr/bin/env python3
"""System info for the eww power menu: CPU/GPU temperature and load, RAM and disk.

  sysinfo.py          JSON (defpoll while the power menu is open)

Everything comes from /proc and /sys (hwmon), so no extra package is needed.
CPU: k10temp / zenpower (AMD) or coretemp (Intel). GPU: the amdgpu card with the most
VRAM (the discrete one when there is also an iGPU), or nvidia-smi when its driver runs.
A value that can't be read is null and the menu shows "--".
"""
import glob
import json
import os
import shutil
import subprocess
import time

GIB = 1024 ** 3


def read(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return None


def read_int(path):
    v = read(path)
    try:
        return int(v)
    except (TypeError, ValueError):
        return None


def hwmons():
    """(name, dir) of every hwmon sensor chip."""
    for d in sorted(glob.glob("/sys/class/hwmon/hwmon*")):
        yield read(f"{d}/name") or "", d


def temp(d, labels):
    """°C of the first sensor of hwmon dir d whose label is in labels (else temp1)."""
    for inp in sorted(glob.glob(f"{d}/temp*_input")):
        if read(inp.replace("_input", "_label")) in labels:
            v = read_int(inp)
            return round(v / 1000) if v is not None else None
    v = read_int(f"{d}/temp1_input")
    return round(v / 1000) if v is not None else None


def cpu_times():
    with open("/proc/stat") as f:
        vals = [int(x) for x in f.readline().split()[1:]]
    idle = vals[3] + vals[4]  # idle + iowait
    return sum(vals), idle


def cpu():
    t0, i0 = cpu_times()
    time.sleep(0.25)
    t1, i1 = cpu_times()
    load = round(100 * (1 - (i1 - i0) / (t1 - t0))) if t1 > t0 else 0
    t = None
    for name, d in hwmons():
        if name in ("k10temp", "zenpower"):
            t = temp(d, ("Tctl", "Tdie"))
        elif name == "coretemp":
            t = temp(d, ("Package id 0",))
        if t is not None:
            break
    return {"temp": t, "load": load}


def gpu():
    best = None
    for name, d in hwmons():
        if name != "amdgpu":
            continue
        dev = os.path.realpath(f"{d}/device")
        vram = read_int(f"{dev}/mem_info_vram_total") or 0
        if best is None or vram > best[0]:
            best = (vram, d, dev)
    if best:
        vram, d, dev = best
        used = read_int(f"{dev}/mem_info_vram_used") or 0
        return {"temp": temp(d, ("edge",)),
                "load": read_int(f"{dev}/gpu_busy_percent") or 0,
                "vram": f"{used / GIB:.1f}/{vram / GIB:.0f} GiB" if vram else ""}
    if shutil.which("nvidia-smi"):
        try:
            out = subprocess.run(
                ["nvidia-smi", "--query-gpu=temperature.gpu,utilization.gpu,memory.used,memory.total",
                 "--format=csv,noheader,nounits"],
                capture_output=True, text=True, timeout=3).stdout.splitlines()[0]
            t, load, used, total = (int(x) for x in out.split(","))
            return {"temp": t, "load": load, "vram": f"{used / 1024:.1f}/{total / 1024:.0f} GiB"}
        except (OSError, subprocess.SubprocessError, IndexError, ValueError):
            pass
    return {"temp": None, "load": 0, "vram": ""}


def ram():
    info = {}
    with open("/proc/meminfo") as f:
        for line in f:
            k, v = line.split(":", 1)
            info[k] = int(v.split()[0]) * 1024
    total, used = info["MemTotal"], info["MemTotal"] - info["MemAvailable"]
    return {"perc": round(100 * used / total),
            "text": f"{used / GIB:.1f}/{total / GIB:.0f} GiB"}


def disk(path="/"):
    s = os.statvfs(path)
    total = s.f_blocks * s.f_frsize
    free = s.f_bavail * s.f_frsize
    used = total - s.f_bfree * s.f_frsize
    return {"perc": round(100 * used / total) if total else 0,
            "text": f"{free / GIB:.0f} GiB free of {total / GIB:.0f}"}


print(json.dumps({"cpu": cpu(), "gpu": gpu(), "ram": ram(), "disk": disk()}))
