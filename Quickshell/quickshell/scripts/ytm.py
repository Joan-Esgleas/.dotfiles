#!/usr/bin/env python3
"""YouTube Music for the shell: the music menu (menus/MusicMenu.qml) and its card in the audio menu.
A small daemon (ytmusicapi + mpv) and its command line; every button runs one of these.

  ytm.py setup                  Python venv with ytmusicapi and yt-dlp (the daemon runs it if missing)
  ytm.py auth                   log in: paste the request headers of music.youtube.com (below)
  ytm.py login                  the same, step by step for a terminal (the menu's log in button)
  ytm.py daemon                 run the daemon (the other commands start it when needed)
  ytm.py watch <player|lists>   print the state as JSON, one line per change (the shell reads it)

Playback
  ytm.py toggle | next | prev | autoplay
  ytm.py seek <seconds>

Library and search (results go to the "lists" state)
  ytm.py tab <queue|search|top|playlists|playlist>
  ytm.py search                 read the search text from stdin (results after a short pause)
  ytm.py open <playlistId>      show a playlist's songs
  ytm.py refresh                reload playlists and history from YouTube Music

Queue (a <videoId> must have been shown in a list or the queue)
  ytm.py play <videoId>         play now
  ytm.py next-up <videoId>      play after the current song
  ytm.py add <videoId>          add to the end of the queue
  ytm.py radio <videoId>        play now and replace what's next with its radio
  ytm.py playlist-play <playlistId> [shuffle]
  ytm.py playlist-add <playlistId>
  ytm.py q-jump|q-remove|q-next <index>    (index in mpv's playlist, as the queue shows it)
  ytm.py q-clear                remove everything after the current song

Needs mpv, mpv-mpris and nodejs (requirements*.txt); ytmusicapi and yt-dlp live in a venv in
~/.local/share/ytm-widget/venv. When YouTube changes something and songs stop playing or
searches fail, update them: ytm.py setup.

Logging in (search works without it; Top and Playlists need it): open music.youtube.com
logged in, DevTools (F12) -> Network, click Library, take a POST request to "browse" and copy
its request headers (Firefox: right click -> Copy -> Copy Request Headers). Run ytm.py auth,
paste them, Ctrl-D. They're kept in ~/.config/ytm-widget/browser.json (mode 600): they give
access to the account, don't share that file. Run auth again when the login expires.

mpv's playlist is the queue: media keys and anything that speaks MPRIS (playerctl, the
audio menu) work through mpv-mpris. mpv doesn't fetch from YouTube itself: YouTube refuses
a plain request for the audio and only answers with it asked for in pieces (&range=a-b);
without a login it also answers only a few seconds after the stream is found (~5 s, the ad
slot, "available_at"). So the daemon finds the stream with yt-dlp (with the login's cookies:
a Premium account gets 256k audio and no wait), waits if it must, and passes it on to mpv in
pieces from a server on 127.0.0.1; mpv asks for the position it needs, so seeking works. A
song takes ~3 s to start (~8 s without Premium); the next one in the queue is found while
the current one plays.
Most played songs are counted here (a song counts after 30 s): YouTube Music has no such
list. Play counts and song info: ~/.cache/ytm-widget/library.json, covers in thumbs/, log in
daemon.log.
"""
import asyncio
import fcntl
import hashlib
import json
import os
import random
import re
import shutil
import socket
import subprocess
import sys
import time
import urllib.parse

DATA_HOME = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
VENV_DIR = os.path.join(DATA_HOME, "ytm-widget", "venv")
VENV_PY = os.path.join(VENV_DIR, "bin", "python")
PACKAGES = ["ytmusicapi", "yt-dlp[default]"]
CONFIG_DIR = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "ytm-widget")
CACHE_DIR = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "ytm-widget")
RUN_DIR = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or f"/tmp/ytm-widget-{os.getuid()}", "ytm-widget")
AUTH_FILE = os.path.join(CONFIG_DIR, "browser.json")
THUMBS = os.path.join(CACHE_DIR, "thumbs")
LIBRARY = os.path.join(CACHE_DIR, "library.json")
LOG = os.path.join(CACHE_DIR, "daemon.log")
CTL_SOCK = os.path.join(RUN_DIR, "ctl.sock")
MPV_SOCK = os.path.join(RUN_DIR, "mpv.sock")
LOCK = os.path.join(RUN_DIR, "daemon.lock")

SAFE_ID = re.compile(r"^[A-Za-z0-9_-]{1,64}$")
VIDEO_URL = "https://music.youtube.com/watch?v="
VIDEO_IN_URL = re.compile(r"/stream/([A-Za-z0-9_-]+)$")
STREAM_CHUNK = 1 << 20    # YouTube answers 403 unless the audio is asked for in ranges (&range=a-b)
STREAM_TTL = 3 * 3600     # stream URLs expire after ~6 h
TABS = ("queue", "search", "top", "playlists", "playlist")
COUNT_AFTER = 30          # seconds played before a song counts as played
KEEP_PLAYED = 20          # finished songs kept in mpv's playlist (for "previous")
RADIO_SIZE = 20

ITEM = {"kind": "", "videoId": "", "playlistId": "", "title": "", "artist": "", "album": "",
        "duration": "", "count": "", "text": "", "plays": "", "thumb": "", "art": ""}

EMPTY = {
    "player": {"status": "stopped", "title": "", "artist": "", "art": "", "videoId": "",
               "pos": 0, "dur": 0, "pos_str": "0:00", "dur_str": "0:00",
               "autoplay": True, "has_prev": False, "has_next": False, "online": False,
               "error": ""},
    "lists": {"tab": "queue", "auth": False, "expired": False, "queue": [], "has_results": False,
              "view": {"title": "", "loading": False, "error": "", "items": [], "id": ""}},
}


# Headers a browser copies that break ytmusicapi's requests: Firefox's "Copy Request Headers"
# has content-encoding: gzip (the body ytmusicapi sends isn't compressed: YouTube answers
# with an error page, "Expecting value: line 1 column 1"), the request line, and HTTP/2 ones
BAD_HEADERS = {"content-encoding", "content-length", "accept-encoding", "connection", "te",
               "priority", "alt-used", "host"}


def clean_headers(headers):
    return {k: v for k, v in headers.items()
            if k.lower() not in BAD_HEADERS and " " not in k and not k.startswith(":")}


def add_cookies(jar, header):
    """A Cookie header ("a=1; b=2") into a cookie jar, for youtube.com."""
    from http.cookiejar import Cookie
    expires = int(time.time()) + 86400
    for part in header.split(";"):
        name, sep, value = part.strip().partition("=")
        if sep and name:
            jar.set_cookie(Cookie(0, name, value, None, False, ".youtube.com", True, True, "/", True,
                                  True, expires, False, None, None, {}))


def in_venv():
    """True when running in the venv. Its python is a link to the system one, so only
    sys.prefix tells them apart."""
    return os.path.realpath(sys.prefix) == os.path.realpath(VENV_DIR)


def setup():
    """Create the venv (or update its packages)."""
    if not os.path.exists(VENV_PY):
        print("ytm: creating " + VENV_DIR, file=sys.stderr, flush=True)
        subprocess.run([sys.executable, "-m", "venv", VENV_DIR], check=True)
    print("ytm: installing " + ", ".join(PACKAGES), file=sys.stderr, flush=True)
    subprocess.run([VENV_PY, "-m", "pip", "install", "-q", "-U", *PACKAGES], check=True)
    for prog, pkg in (("mpv", "mpv mpv-mpris"), ("node", "nodejs")):
        if not shutil.which(prog):
            print(f"ytm: {prog} is missing (sudo dnf install {pkg})", file=sys.stderr)


def into_venv(cmd):
    """Run this script's <cmd> in the venv (creating it first if needed)."""
    if not os.path.exists(VENV_PY):
        setup()
    os.execv(VENV_PY, [VENV_PY, os.path.realpath(__file__), cmd])


def fmt_time(s):
    s = int(s or 0)
    return f"{s // 3600}:{s % 3600 // 60:02d}:{s % 60:02d}" if s >= 3600 else f"{s // 60}:{s % 60:02d}"


# ---------------------------------------------------------------- client side (stdlib only)

def connect(start=True):
    for attempt in range(60):
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        try:
            s.connect(CTL_SOCK)
            return s
        except OSError:
            s.close()
            if not start:
                return None
            if attempt == 0:
                start_daemon()
            time.sleep(0.1 if attempt < 30 else 0.5)
    return None


def start_daemon():
    os.makedirs(CACHE_DIR, exist_ok=True)
    py = VENV_PY if os.path.exists(VENV_PY) else sys.executable
    with open(LOG, "ab") as log:
        subprocess.Popen([py, os.path.realpath(__file__), "daemon"], stdin=subprocess.DEVNULL,
                         stdout=log, stderr=log, start_new_session=True)


def send(cmd, *args):
    s = connect()
    if not s:
        sys.exit("ytm: the daemon didn't start (see " + LOG + ")")
    with s:
        s.sendall((json.dumps({"cmd": cmd, "args": list(args)}) + "\n").encode())
        reply = s.makefile().readline()
    try:
        reply = json.loads(reply)
    except ValueError:
        reply = {"error": "no reply"}
    if reply.get("error"):
        sys.exit("ytm: " + reply["error"])


def watch(topic):
    """Print the topic's state on every change; keep going (and restart the daemon) if it dies."""
    print(json.dumps(EMPTY[topic]), flush=True)
    while True:
        s = connect()
        if s:
            try:
                with s:
                    s.sendall((json.dumps({"cmd": "watch", "args": [topic]}) + "\n").encode())
                    for line in s.makefile():
                        print(line.strip(), flush=True)
            except OSError:
                pass
            print(json.dumps(EMPTY[topic]), flush=True)
        time.sleep(2)


def auth():
    if not os.path.exists(VENV_PY):
        setup()
    print("Paste the request headers of a music.youtube.com request (see ytm.py --help), then Ctrl-D:",
          file=sys.stderr)
    raw = sys.stdin.read()
    p = subprocess.run([VENV_PY, os.path.realpath(__file__), "_auth"], input=raw, text=True)
    sys.exit(p.returncode)


LOGIN_HELP = """
  Log in to YouTube Music
  -----------------------
  Search works without logging in; your playlists, history and Premium audio need it.
  The widget logs in with the request headers your browser sends to YouTube Music:

   1. In the private window that just opened (music.youtube.com), log in to your account.
      Private, so nothing else you browse renews those cookies and breaks the copied ones.
   2. Open the developer tools: F12 (or Ctrl+Shift+I) -> "Network" tab.
   3. In YouTube Music click "Library" (or any page), then type  browse  in the
      Network filter box and click a POST request named  browse?...
   4. Copy its request headers:
        Firefox:  right click it -> Copy Value -> Copy Request Headers
        Chrome:   Headers tab -> "Request Headers" -> select them all from  accept: ...
                  down to the last one, and copy (or right click -> Copy -> Copy request headers)
   5. Paste them here and press Enter twice (or Ctrl-D).
   6. Close the private window WITHOUT logging out (logging out would end the session
      the widget uses).

  They're saved in ~/.config/ytm-widget/browser.json (only you can read it). They give
  access to your account: don't share that file. When YouTube logs you out, do this again.
"""


def read_pasted():
    """Lines pasted in the terminal until an empty line or Ctrl-D, without showing them
    (the cookies are long and secret). -> text"""
    import termios
    fd = sys.stdin.fileno()
    old = None
    if os.isatty(fd):
        old = termios.tcgetattr(fd)
        new = termios.tcgetattr(fd)
        new[3] &= ~termios.ECHO
        termios.tcsetattr(fd, termios.TCSANOW, new)
    lines = []
    try:
        for line in sys.stdin:
            if not line.strip():
                if lines:
                    break
                continue
            lines.append(line.rstrip("\n"))
            print(f"\r  {len(lines)} lines read…", end="", flush=True)
    finally:
        if old is not None:
            termios.tcsetattr(fd, termios.TCSANOW, old)
        print()
    return "\n".join(lines) + "\n" if lines else ""


# The flag that opens a private window, by browser (the desktop file's or command's name)
PRIVATE_FLAGS = [
    (("firefox", "librewolf", "waterfox", "floorp", "zen", "mullvad"), "--private-window"),
    (("chrom", "brave", "vivaldi", "edge", "thorium", "helium"), "--incognito"),
    (("opera",), "--private"),
]


def private_browser(url):
    """The command that opens url in a private window of the default browser (from its desktop
    file, so flatpaks work too), or None if it doesn't know how."""
    import shlex
    try:
        desktop = subprocess.run(["xdg-settings", "get", "default-web-browser"], capture_output=True,
                                 text=True, timeout=5).stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        desktop = ""
    dirs = [os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")]
    dirs += (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":")
    dirs += [os.path.expanduser("~/.local/share/flatpak/exports/share"), "/var/lib/flatpak/exports/share"]
    exec_line = ""
    for d in dirs if desktop else []:
        try:
            with open(os.path.join(d, "applications", desktop)) as f:
                in_entry = False
                for line in f:
                    line = line.strip()
                    if line.startswith("["):
                        in_entry = line == "[Desktop Entry]"
                    elif in_entry and line.startswith("Exec="):
                        exec_line = line[5:]
                        break
        except OSError:
            continue
        if exec_line:
            break
    try:
        # without the field codes (%U) and flatpak's file-forwarding marks (@@u ... @@)
        cmd = [a for a in shlex.split(exec_line) if not re.fullmatch(r"%[a-zA-Z]|@@[a-zA-Z]?", a)]
    except ValueError:
        cmd = []
    if not cmd:  # no desktop file: the first browser found
        for name in ("firefox", "librewolf", "chromium-browser", "chromium", "google-chrome", "brave-browser"):
            if shutil.which(name):
                cmd = [name]
                break
    names = (desktop + " " + " ".join(os.path.basename(a) for a in cmd)).lower()
    for keys, flag in PRIVATE_FLAGS:
        if cmd and any(k in names for k in keys):
            return cmd + [flag, url]
    return None


def login():
    """ytm.py login: open YouTube Music, explain how to copy the headers, read them, log in."""
    if not os.path.exists(VENV_PY):
        print("Installing ytmusicapi and yt-dlp first (once)…")
        setup()
    print(LOGIN_HELP)
    url = "https://music.youtube.com/library"
    cmd = private_browser(url)
    try:
        if cmd is None:
            raise OSError
        subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, start_new_session=True)
    except OSError:
        print(f"  Open {url} in a private (incognito) window of your browser.\n")
    while True:
        print("  Paste the request headers (nothing shows while you paste), then Enter twice:")
        try:
            raw = read_pasted()
        except KeyboardInterrupt:
            print("\n  Cancelled.")
            return 1
        if not raw:
            print("  Nothing pasted: cancelled.")
            time.sleep(2)
            return 1
        if "cookie" not in raw.lower():
            print("  Those have no Cookie header: copy the request headers (not the response ones)"
                  "\n  of a request to music.youtube.com while logged in.\n")
            continue
        p = subprocess.run([VENV_PY, os.path.realpath(__file__), "_auth"], input=raw, text=True)
        if p.returncode == 0:
            print("\n  Done: logged in. The music menu has your playlists now.")
            try:
                input("  Press Enter to close.")
            except (EOFError, KeyboardInterrupt):
                pass
            return 0
        print("  Try again with the headers of another request (a POST to browse).\n")


def _auth(raw):
    import ytmusicapi
    os.makedirs(CONFIG_DIR, exist_ok=True)
    try:
        ytmusicapi.setup(filepath=AUTH_FILE, headers_raw=raw)
    except Exception as e:
        sys.exit(f"ytm: those headers don't work: {e}")
    with open(AUTH_FILE) as f:
        headers = clean_headers(json.load(f))
    with open(AUTH_FILE, "w") as f:
        json.dump(headers, f, indent=1)
    os.chmod(AUTH_FILE, 0o600)
    print("Logged in: " + AUTH_FILE, file=sys.stderr)
    s = connect(start=False)
    if s:
        with s:
            s.sendall(b'{"cmd": "reload-auth", "args": []}\n')
            s.makefile().readline()


# ---------------------------------------------------------------- mpv

class Mpv:
    def __init__(self, on_change):
        self.on_change = on_change
        self.props = {}
        self.pending = {}
        self.next_id = 1
        self.proc = None
        self.writer = None
        self.error = ""

    async def start(self):
        if os.path.exists(MPV_SOCK):
            os.unlink(MPV_SOCK)
        mpv = shutil.which("mpv")
        if not mpv:
            raise RuntimeError("mpv isn't installed (sudo dnf install mpv mpv-mpris)")
        args = [mpv, "--idle=yes", "--no-video", "--force-window=no", "--audio-display=no",
                "--terminal=no", "--input-ipc-server=" + MPV_SOCK, "--prefetch-playlist=yes",
                "--ytdl=no", "--title=YouTube Music", "--keep-open=no"]
        self.proc = await asyncio.create_subprocess_exec(*args, stdin=subprocess.DEVNULL,
                                                         stdout=subprocess.DEVNULL)
        for _ in range(100):
            if os.path.exists(MPV_SOCK):
                break
            await asyncio.sleep(0.05)
        reader, self.writer = await asyncio.open_unix_connection(MPV_SOCK)
        asyncio.create_task(self._read(reader))
        for i, name in enumerate(("pause", "duration", "playlist", "playlist-pos", "idle-active",
                                  "metadata", "media-title"), start=1):
            await self.command("observe_property", i, name)

    async def _read(self, reader):
        while line := await reader.readline():
            try:
                msg = json.loads(line)
            except ValueError:
                continue
            if "request_id" in msg:
                fut = self.pending.pop(msg["request_id"], None)
                if fut and not fut.done():
                    fut.set_result(msg)
            elif msg.get("event") == "property-change":
                self.props[msg["name"]] = msg.get("data")
                self.on_change(msg["name"])
        print("mpv exited", flush=True)
        os._exit(1)

    async def command(self, *args):
        if not self.writer:
            raise RuntimeError(self.error or "mpv isn't running")
        rid = self.next_id
        self.next_id += 1
        fut = asyncio.get_running_loop().create_future()
        self.pending[rid] = fut
        self.writer.write((json.dumps({"command": list(args), "request_id": rid}) + "\n").encode())
        await self.writer.drain()
        msg = await asyncio.wait_for(fut, 10)
        if msg.get("error") != "success":
            raise RuntimeError(f"mpv {args[0]}: {msg.get('error')}")
        return msg.get("data")

    async def get(self, name, default=None):
        try:
            return await self.command("get_property", name)
        except RuntimeError:
            return default


# ---------------------------------------------------------------- daemon

def thumb_url(item):
    thumbs = item.get("thumbnails") or item.get("thumbnail") or []
    if isinstance(thumbs, dict):
        thumbs = thumbs.get("thumbnails") or []
    if not thumbs:
        return ""
    best = min(thumbs, key=lambda t: abs((t.get("width") or 0) - 120))
    return best.get("url") or ""


def track_meta(t):
    artists = ", ".join(a["name"] for a in (t.get("artists") or []) if a.get("name"))
    album = (t.get("album") or {}).get("name") if isinstance(t.get("album"), dict) else ""
    return {"videoId": t["videoId"], "title": t.get("title") or "", "artist": artists,
            "album": album or "", "duration": t.get("duration") or t.get("length") or "",
            "thumb": thumb_url(t)}


class Daemon:
    def __init__(self):
        self.mpv = Mpv(self.mpv_changed)
        self.yt = None
        self.auth = False
        self.expired = False       # YouTube answered as logged out: log in again
        self.cookie = ""          # the login's Cookie header, for yt-dlp
        self.api_lock = asyncio.Lock()
        self.watchers = {"player": set(), "lists": set()}
        self.last_sent = {"player": None, "lists": None}
        self.tab = "queue"
        self.prev_tab = "queue"
        self.views = {t: {"title": "", "loading": False, "error": "", "items": [], "id": ""}
                      for t in TABS if t != "queue"}
        self.query = ""
        self.search_task = None
        self.time_pos = 0
        self.autoplay = True
        self.counted = None        # playlist entry id already counted as played
        self.radio_for = None      # playlist entry id whose radio was already appended
        self.thumb_jobs = set()
        self.port = 0
        self.streams = {}          # videoId -> stream URL, size, headers (from yt-dlp)
        self.resolving = {}
        self.dirty = asyncio.Event()
        self.lib = {"tracks": {}, "plays": {}}
        try:
            with open(LIBRARY) as f:
                self.lib.update(json.load(f))
        except (OSError, ValueError):
            pass

    # ---------- YouTube Music

    def load_api(self):
        from ytmusicapi import YTMusic
        if os.path.exists(AUTH_FILE):
            try:
                with open(AUTH_FILE) as f:
                    headers = clean_headers(json.load(f))
                self.yt, self.auth = YTMusic(json.dumps(headers)), True
                self.expired = False
                self.cookie = next((v for k, v in headers.items() if k.lower() == "cookie"), "")
                return
            except Exception as e:  # broken or expired headers: search still works without them
                print("auth:", e, flush=True)
        self.yt, self.auth, self.cookie = YTMusic(), False, ""

    async def api(self, fn, *args, **kw):
        async with self.api_lock:
            return await asyncio.to_thread(getattr(self.yt, fn), *args, **kw)

    def remember(self, tracks):
        out = []
        for t in tracks:
            if not t or not t.get("videoId") or not SAFE_ID.match(t["videoId"]):
                continue
            m = track_meta(t)
            self.lib["tracks"][m["videoId"]] = m
            out.append(m)
        self.save_lib()
        return out

    def save_lib(self):
        os.makedirs(CACHE_DIR, exist_ok=True)
        tmp = LIBRARY + ".tmp"
        with open(tmp, "w") as f:
            json.dump(self.lib, f)
        os.replace(tmp, LIBRARY)

    # ---------- thumbnails (the menus show local files)

    def art(self, key, url):
        if not url:
            return ""
        path = os.path.join(THUMBS, hashlib.sha1(key.encode()).hexdigest()[:16] + ".jpg")
        if os.path.exists(path):
            return path
        if key not in self.thumb_jobs:
            self.thumb_jobs.add(key)
            asyncio.create_task(self.fetch_thumb(key, url, path))
        return ""

    async def fetch_thumb(self, key, url, path):
        def get():
            import requests
            r = requests.get(url, timeout=10)
            r.raise_for_status()
            os.makedirs(THUMBS, exist_ok=True)
            with open(path + ".tmp", "wb") as f:
                f.write(r.content)
            os.replace(path + ".tmp", path)
        try:
            await asyncio.to_thread(get)
        except Exception as e:
            print("thumb:", e, flush=True)
        self.thumb_jobs.discard(key)
        self.changed()

    # ---------- state

    def entries(self):
        """mpv's playlist as [(index, entry, videoId)]."""
        out = []
        for i, e in enumerate(self.mpv.props.get("playlist") or []):
            m = VIDEO_IN_URL.search(e.get("filename", ""))
            out.append((i, e, m.group(1) if m else ""))
        return out

    def pos(self):
        p = self.mpv.props.get("playlist-pos")
        return p if isinstance(p, int) else -1

    def item(self, vid, **extra):
        m = dict(self.lib["tracks"].get(vid) or {"videoId": vid, "title": vid, "artist": "",
                                                  "album": "", "duration": "", "thumb": ""})
        m["art"] = self.art(vid, m.get("thumb", ""))
        m.update(extra)
        return m

    def player_state(self):
        props, pos = self.mpv.props, self.pos()
        ents = self.entries()
        cur = ents[pos] if 0 <= pos < len(ents) else None
        st = dict(EMPTY["player"], autoplay=self.autoplay, online=True, error=self.mpv.error)
        if cur and not props.get("idle-active"):
            m = self.item(cur[2])
            meta = props.get("metadata") or {}
            dur = props.get("duration") or 0
            st.update(videoId=cur[2], art=m["art"],
                      title=m["title"] if m["title"] != cur[2] else (props.get("media-title") or ""),
                      artist=m["artist"] or meta.get("artist") or meta.get("ARTIST") or "",
                      pos=round(self.time_pos or 0), dur=round(dur),
                      pos_str=fmt_time(self.time_pos), dur_str=fmt_time(dur),
                      status="loading" if not dur else ("paused" if props.get("pause") else "playing"),
                      has_prev=pos > 0, has_next=pos < len(ents) - 1)
        return st

    def lists_state(self):
        pos = self.pos()
        queue = [self.item(vid, index=i) for i, _, vid in self.entries() if i > pos]
        view = self.views.get(self.tab) or EMPTY["lists"]["view"]
        if view["items"]:
            # every item gets all the keys: the menus read them without checking
            view = dict(view, items=[{**ITEM, **it, "plays": str(it.get("plays") or ""),
                                      "art": self.art(it.get("videoId") or it.get("playlistId") or "",
                                                      it.get("thumb", ""))}
                                     for it in view["items"]])
        return {"tab": self.tab, "auth": self.auth, "expired": self.expired, "queue": queue, "view": view,
                "has_results": bool(self.query)}

    def changed(self):
        self.dirty.set()

    def mpv_changed(self, name):
        self.changed()
        if name in ("playlist", "playlist-pos"):
            asyncio.create_task(self.after_playlist_change())

    async def broadcaster(self):
        while True:
            await self.dirty.wait()
            await asyncio.sleep(0.05)   # one update for a burst of changes
            self.dirty.clear()
            for topic, fn in (("player", self.player_state), ("lists", self.lists_state)):
                if not self.watchers[topic]:
                    continue
                line = json.dumps(fn())
                if line == self.last_sent[topic]:
                    continue
                self.last_sent[topic] = line
                for w in list(self.watchers[topic]):
                    try:
                        w.write((line + "\n").encode())
                        await w.drain()
                    except (ConnectionError, OSError):
                        self.watchers[topic].discard(w)

    async def ticker(self):
        """Position once a second (mpv would report it many times a second), and play counts."""
        while True:
            await asyncio.sleep(1)
            if self.mpv.props.get("idle-active") or self.mpv.props.get("pause"):
                continue
            self.time_pos = await self.mpv.get("time-pos", 0) or 0
            self.changed()
            pos, ents = self.pos(), self.entries()
            if not (0 <= pos < len(ents)):
                continue
            _, entry, vid = ents[pos]
            dur = self.mpv.props.get("duration") or 0
            if vid and entry.get("id") != self.counted and self.time_pos >= min(COUNT_AFTER, dur / 2 or COUNT_AFTER):
                self.counted = entry.get("id")
                n, _ = self.lib["plays"].get(vid, [0, 0])
                self.lib["plays"][vid] = [n + 1, int(time.time())]
                self.save_lib()
                if self.tab == "top":
                    asyncio.create_task(self.load_top(quiet=True))

    async def after_playlist_change(self):
        pos, ents = self.pos(), self.entries()
        self.time_pos = 0 if pos < 0 else self.time_pos
        if pos > KEEP_PLAYED:
            await self.mpv.command("playlist-remove", 0)
            return
        asyncio.create_task(self.prefetch_next())
        # Autoplay: when the last song starts, append its radio
        if self.autoplay and ents and pos == len(ents) - 1:
            _, entry, vid = ents[pos]
            if vid and entry.get("id") != self.radio_for:
                self.radio_for = entry.get("id")
                try:
                    tracks = await self.radio_tracks(vid)
                except Exception as e:
                    print("autoplay:", e, flush=True)
                    return
                queued = {v for _, _, v in self.entries()}
                for m in tracks:
                    if m["videoId"] not in queued:
                        await self.enqueue(m["videoId"], "append")

    async def radio_tracks(self, vid):
        w = await self.api("get_watch_playlist", videoId=vid, limit=RADIO_SIZE, radio=True)
        return [m for m in self.remember(w.get("tracks") or []) if m["videoId"] != vid]

    # ---------- stream server: mpv plays http://127.0.0.1:<port>/stream/<videoId>
    # YouTube refuses a plain GET of the audio (403) and only serves it in pieces asked for
    # with &range=a-b in the URL, like yt-dlp downloads it. mpv can't do that, so the daemon
    # finds the stream with yt-dlp and passes it on piece by piece. Seeking works: mpv's
    # Range header picks where to start.

    def _resolve(self, vid):
        import yt_dlp
        opts = {"format": "bestaudio/best", "quiet": True, "no_warnings": True, "noplaylist": True,
                "js_runtimes": {"node": {"path": None}, "deno": {"path": None}}}
        with yt_dlp.YoutubeDL(opts) as ydl:
            # Logged in (the login's cookies, kept in memory: a cookie file would be rewritten
            # by every yt-dlp run), YouTube gives a Premium account its 256k audio with no
            # wait. Without them the stream only works after ~5 s (the ad slot, available_at).
            add_cookies(ydl.cookiejar, self.cookie)
            info = ydl.extract_info(VIDEO_URL + vid, download=False)
        url = info["url"]
        size = info.get("filesize") or int((urllib.parse.parse_qs(urllib.parse.urlparse(url).query)
                                            .get("clen") or [0])[0])
        if not size:
            raise RuntimeError("unknown stream size")
        ctype = {"webm": "audio/webm", "m4a": "audio/mp4", "mp4": "audio/mp4"}.get(info.get("ext"),
                                                                                 "application/octet-stream")
        # YouTube refuses the URL (403) until available_at, a few seconds away (an "ad" the
        # client is supposed to show first); yt-dlp's downloader waits for it too
        return {"url": url, "size": size, "type": ctype, "headers": info.get("http_headers") or {},
                "time": time.time(), "available_at": info.get("available_at") or 0}

    async def resolve(self, vid, fresh=False):
        s = self.streams.get(vid)
        if s and not fresh and time.time() - s["time"] < STREAM_TTL:
            return s
        if vid not in self.resolving:      # one yt-dlp run per song, even if mpv asks twice
            self.resolving[vid] = asyncio.ensure_future(asyncio.to_thread(self._resolve, vid))
        try:
            s = await self.resolving[vid]
        finally:
            self.resolving.pop(vid, None)
        self.streams[vid] = s
        wait = s["available_at"] - time.time()
        if wait > 0:
            await asyncio.sleep(wait + 0.3)
        return s

    async def prefetch_next(self):
        """Find the next song's stream while this one plays, so it starts without the wait."""
        pos, ents = self.pos(), self.entries()
        if 0 <= pos + 1 < len(ents) and ents[pos + 1][2]:
            try:
                await self.resolve(ents[pos + 1][2])
            except Exception as e:
                print("prefetch:", repr(e)[:200], flush=True)

    def _fetch(self, s, start, end):
        import requests
        if not hasattr(self, "http"):
            self.http = requests.Session()
        r = self.http.get(f"{s['url']}&range={start}-{end}", headers=s["headers"], timeout=20)
        r.raise_for_status()
        return r.content

    async def stream_client(self, reader, writer):
        try:
            head = (await reader.readuntil(b"\r\n\r\n")).decode("latin-1").split("\r\n")
            method, path, _ = head[0].split(" ", 2)
            headers = {k.strip().lower(): v.strip() for k, v in
                       (line.split(":", 1) for line in head[1:] if ":" in line)}
            m = re.fullmatch(r"/stream/([A-Za-z0-9_-]{1,64})", path)
            if not m:
                writer.write(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n")
                return
            vid = m.group(1)
            try:
                s = await self.resolve(vid)
            except Exception as e:
                print(f"stream {vid}:", repr(e)[:300], flush=True)
                writer.write(b"HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\n\r\n")
                return
            size = s["size"]
            start, end = 0, size - 1
            rng = re.fullmatch(r"bytes=(\d*)-(\d*)", headers.get("range", ""))
            if rng and (rng.group(1) or rng.group(2)):
                if rng.group(1):
                    start = int(rng.group(1))
                    end = min(int(rng.group(2)), size - 1) if rng.group(2) else size - 1
                else:                                    # bytes=-N: the last N bytes
                    start = max(size - int(rng.group(2)), 0)
                if start >= size:
                    writer.write(f"HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */{size}"
                                 f"\r\nContent-Length: 0\r\n\r\n".encode())
                    return
            lines = ["HTTP/1.1 206 Partial Content" if rng else "HTTP/1.1 200 OK",
                     f"Content-Type: {s['type']}", f"Content-Length: {end - start + 1}",
                     "Accept-Ranges: bytes", "Connection: close"]
            if rng:
                lines.append(f"Content-Range: bytes {start}-{end}/{size}")
            writer.write(("\r\n".join(lines) + "\r\n\r\n").encode())
            if method == "HEAD":
                return
            pos, retried = start, False
            while pos <= end:
                try:
                    data = await asyncio.to_thread(self._fetch, s, pos, min(pos + STREAM_CHUNK - 1, end))
                except Exception as e:
                    if retried:                          # mpv sees a short file and moves on
                        print(f"stream {vid}:", repr(e)[:300], flush=True)
                        return
                    retried = True                       # the URL may have expired: find it again
                    s = await self.resolve(vid, fresh=True)
                    continue
                if not data:
                    return
                writer.write(data)
                await writer.drain()
                pos += len(data)
        except (ConnectionError, asyncio.IncompleteReadError, ValueError):
            pass                                         # mpv closed it (seek, skip)
        finally:
            writer.close()

    # ---------- views

    def error_text(self, e):
        """What the menu shows for a failed view. Expired headers don't fail on their own:
        YouTube answers as if logged out (a "Sign in" page ytmusicapi can't parse, or an
        error with no message), so those mean: log in again."""
        text = str(e)
        logged_out = ("signInEndpoint" in text or "singleColumnBrowseResultsRenderer" in text
                      or (type(e).__name__ == "YTMusicServerError" and text in ("", "None")))
        if self.auth and logged_out:
            self.expired = True
            return "YouTube Music logged you out: log in again"
        return text[:200] if text and text != "None" else type(e).__name__

    def set_view(self, tab, **kw):
        self.views[tab] = dict(self.views[tab], **kw)
        self.changed()

    async def load(self, tab, coro, title="", id=""):
        self.set_view(tab, loading=True, error="", title=title, id=id,
                      items=[] if self.views[tab].get("id") != id else self.views[tab]["items"])
        try:
            items = await coro
        except Exception as e:
            print(f"{tab}:", repr(e), flush=True)
            self.set_view(tab, loading=False, error=self.error_text(e))
            return
        self.set_view(tab, loading=False, items=items)

    async def do_search(self, query):
        await asyncio.sleep(0.35)      # wait for the typing to stop
        res = await self.api("search", query, filter="songs", limit=25)
        if query != self.query:
            return self.views["search"]["items"]
        return [dict(m, kind="track") for m in self.remember(res)]

    async def load_top(self, quiet=False):
        async def get():
            plays = sorted(self.lib["plays"].items(), key=lambda kv: (-kv[1][0], -kv[1][1]))
            items = []
            top = [(v, n) for v, (n, _) in plays if v in self.lib["tracks"]][:25]
            if top:
                items.append({"kind": "section", "text": "MOST PLAYED"})
                items += [dict(self.lib["tracks"][v], kind="track", plays=n) for v, n in top]
            if self.auth:
                hist = self.remember(await self.api("get_history"))
                if hist:
                    items.append({"kind": "section", "text": "RECENTLY PLAYED"})
                    items += [dict(m, kind="track", plays=0) for m in hist[:30]]
            return items
        if quiet:
            try:
                self.set_view("top", items=await get())
            except Exception as e:
                print("top:", e, flush=True)
        else:
            await self.load("top", get(), "Most played")

    async def load_playlists(self):
        async def get():
            if not self.auth:
                raise RuntimeError("Log in to see your playlists: ytm.py auth")
            pls = await self.api("get_library_playlists", limit=None)
            items = []
            if not any(p.get("playlistId") == "LM" for p in pls):
                items.append({"kind": "playlist", "playlistId": "LM", "title": "Liked music",
                              "count": "", "thumb": ""})
            for p in pls:
                if p.get("playlistId") and SAFE_ID.match(p["playlistId"]):
                    items.append({"kind": "playlist", "playlistId": p["playlistId"],
                                  "title": p.get("title") or "", "count": str(p.get("count") or ""),
                                  "thumb": thumb_url(p)})
            return items
        await self.load("playlists", get(), "Playlists")

    async def playlist_tracks(self, plid):
        if plid == "LM":
            if not self.auth:
                raise RuntimeError("Log in to see your liked music: ytm.py auth")
            pl = await self.api("get_liked_songs", limit=500)
        else:
            pl = await self.api("get_playlist", plid, limit=500)
        return pl.get("title") or "", self.remember(pl.get("tracks") or [])

    async def open_playlist(self, plid):
        title = next((p["title"] for p in self.views["playlists"]["items"]
                      if p.get("playlistId") == plid), "")
        self.tab = "playlist"

        async def get():
            name, tracks = await self.playlist_tracks(plid)
            if name:
                self.views["playlist"]["title"] = name
            return [dict(m, kind="track") for m in tracks]
        await self.load("playlist", get(), title, id=plid)

    # ---------- queue

    def known(self, vid):
        if not SAFE_ID.match(vid or ""):
            raise RuntimeError("bad video id")
        if vid not in self.lib["tracks"]:
            raise RuntimeError("unknown song: show it in a list first")
        return vid

    async def enqueue(self, vid, flags):
        """Add a song to mpv's playlist. mpv plays it from the daemon's stream server, with
        "Title · Artist" as its title (what MPRIS, playerctl and Waybar show)."""
        m = self.lib["tracks"].get(vid) or {}
        title = " · ".join(x for x in (m.get("title"), m.get("artist")) if x) or vid
        title = title.encode()
        opts = f"force-media-title=%{len(title)}%".encode() + title    # %n% quotes n bytes
        await self.mpv.command("loadfile", f"http://127.0.0.1:{self.port}/stream/{vid}", flags, -1,
                               opts.decode())

    def index(self, i):
        i = int(i)
        if not 0 <= i < len(self.entries()):
            raise RuntimeError("no such queue entry")
        return i

    async def replace_queue(self, vids):
        if not vids:
            return
        await self.mpv.command("playlist-clear")    # keeps the current song (replaced next)
        await self.enqueue(vids[0], "replace")
        for v in vids[1:]:
            await self.enqueue(v, "append")
        await self.mpv.command("set_property", "pause", False)

    # ---------- commands

    async def handle(self, cmd, args):
        m = self.mpv
        a0 = args[0] if args else ""
        if cmd == "toggle":
            if m.props.get("idle-active") and self.entries():
                await m.command("playlist-play-index", 0)
            else:
                await m.command("cycle", "pause")
        elif cmd == "next":
            await m.command("playlist-next", "force")
        elif cmd == "prev":
            if self.time_pos > 5:
                await m.command("seek", 0, "absolute")
            else:
                await m.command("playlist-prev", "force")
        elif cmd == "seek":
            await m.command("seek", float(a0), "absolute")
            self.time_pos = float(a0)
        elif cmd == "autoplay":
            self.autoplay = not self.autoplay
            self.radio_for = None
            asyncio.create_task(self.after_playlist_change())
        elif cmd == "tab":
            if a0 not in TABS:
                raise RuntimeError("bad tab")
            self.tab = a0
            if a0 == "top":
                asyncio.create_task(self.load_top())
            elif a0 == "playlists" and not self.views["playlists"]["items"]:
                asyncio.create_task(self.load_playlists())
        elif cmd == "search":
            self.query = (a0 or "").strip()
            if self.search_task:
                self.search_task.cancel()
            if not self.query:
                self.set_view("search", items=[], loading=False, error="")
                if self.tab == "search":
                    self.tab = self.prev_tab
            else:
                if self.tab != "search":
                    self.prev_tab = self.tab if self.tab != "playlist" else "playlists"
                    self.tab = "search"
                self.search_task = asyncio.create_task(
                    self.load("search", self.do_search(self.query), self.query))
        elif cmd == "open":
            if not SAFE_ID.match(a0):
                raise RuntimeError("bad playlist id")
            asyncio.create_task(self.open_playlist(a0))
        elif cmd == "refresh":
            self.views["playlists"]["items"] = []
            asyncio.create_task(self.load_playlists() if self.tab == "playlists" else self.load_top())
        elif cmd == "play":
            # insert-next-play only starts the song when nothing is playing: insert it after
            # the current one and jump to it
            vid = self.known(a0)
            if m.props.get("idle-active"):
                await self.enqueue(vid, "replace")
            else:
                pos = self.pos()
                await self.enqueue(vid, "insert-next")
                await m.command("playlist-play-index", pos + 1)
            await m.command("set_property", "pause", False)
        elif cmd == "next-up":
            await self.enqueue(self.known(a0), "insert-next-play"
                               if m.props.get("idle-active") else "insert-next")
        elif cmd == "add":
            await self.enqueue(self.known(a0), "append-play")
        elif cmd == "radio":
            self.known(a0)
            tracks = await self.radio_tracks(a0)
            await self.replace_queue([a0] + [t["videoId"] for t in tracks])
        elif cmd in ("playlist-play", "playlist-add"):
            if not SAFE_ID.match(a0):
                raise RuntimeError("bad playlist id")
            _, tracks = await self.playlist_tracks(a0)
            vids = [t["videoId"] for t in tracks]
            if cmd == "playlist-play":
                if len(args) > 1 and args[1] == "shuffle":
                    random.shuffle(vids)
                await self.replace_queue(vids)
            else:
                for i, v in enumerate(vids):
                    await self.enqueue(v, "append-play" if i == 0 else "append")
        elif cmd == "q-jump":
            await m.command("playlist-play-index", self.index(a0))
            await m.command("set_property", "pause", False)
        elif cmd == "q-remove":
            await m.command("playlist-remove", self.index(a0))
        elif cmd == "q-next":
            i, pos = self.index(a0), self.pos()
            if i > pos + 1:
                await m.command("playlist-move", i, pos + 1)
        elif cmd == "q-clear":
            pos = self.pos()
            for i in range(len(self.entries()) - 1, pos, -1):
                await m.command("playlist-remove", i)
        elif cmd == "reload-auth":
            await asyncio.to_thread(self.load_api)
            self.views["playlists"]["items"] = []
        else:
            raise RuntimeError("unknown command " + cmd)
        self.changed()

    async def client(self, reader, writer):
        try:
            req = json.loads(await reader.readline())
            cmd, args = req.get("cmd", ""), [str(a) for a in req.get("args") or []]
        except (ValueError, AttributeError):
            writer.close()
            return
        if cmd == "watch":
            topic = args[0] if args else ""
            if topic not in self.watchers:
                writer.close()
                return
            self.watchers[topic].add(writer)
            writer.write((json.dumps(self.player_state() if topic == "player"
                                     else self.lists_state()) + "\n").encode())
            await writer.drain()
            await reader.read()            # until the watcher goes away
            self.watchers[topic].discard(writer)
            writer.close()
            return
        try:
            await self.handle(cmd, args)
            reply = {"ok": True}
        except Exception as e:
            print(f"{cmd} {args}:", repr(e), flush=True)
            reply = {"error": str(e) or type(e).__name__}
        writer.write((json.dumps(reply) + "\n").encode())
        await writer.drain()
        writer.close()

    async def run(self):
        await asyncio.to_thread(self.load_api)
        streams = await asyncio.start_server(self.stream_client, "127.0.0.1", 0)
        self.port = streams.sockets[0].getsockname()[1]
        try:
            await self.mpv.start()
        except Exception as e:      # still useful for browsing; the widget shows the error
            self.mpv.error = str(e)
            print("mpv:", e, flush=True)
        if os.path.exists(CTL_SOCK):
            os.unlink(CTL_SOCK)
        server = await asyncio.start_unix_server(self.client, CTL_SOCK)
        os.chmod(CTL_SOCK, 0o600)
        print(f"ytm daemon ready (auth: {self.auth})", flush=True)
        asyncio.create_task(self.broadcaster())
        asyncio.create_task(self.ticker())
        async with server:
            await server.serve_forever()


def daemon():
    os.makedirs(RUN_DIR, mode=0o700, exist_ok=True)
    lock = open(LOCK, "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        sys.exit("ytm: the daemon is already running")
    asyncio.run(Daemon().run())


def main():
    argv = sys.argv[1:]
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__.strip())
        return
    cmd, args = argv[0], argv[1:]
    if cmd == "daemon":
        if not in_venv():
            into_venv("daemon")
        daemon()
    elif cmd == "setup":
        setup()
    elif cmd == "watch":
        if not args or args[0] not in EMPTY:
            sys.exit("usage: ytm.py watch <player|lists>")
        try:
            watch(args[0])
        except (BrokenPipeError, KeyboardInterrupt):   # the shell closed the pipe
            os._exit(0)
    elif cmd == "auth":
        auth()
    elif cmd == "login":
        sys.exit(login())
    elif cmd == "_auth":
        _auth(sys.stdin.read())
    elif cmd == "search":
        send("search", sys.stdin.read().strip() if not args else " ".join(args))
    else:
        send(cmd, *args)


if __name__ == "__main__":
    main()
