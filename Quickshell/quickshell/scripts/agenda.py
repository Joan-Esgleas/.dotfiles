#!/usr/bin/env python3
"""Calendar backend for the calendar menu (Quickshell): month grid, events, new and deleted events.

The calendars come from the accounts in $XDG_CONFIG_HOME/agenda/accounts.json (kept out of
the dotfiles: it has the tokens), added with `agenda.py setup`: a Google account, any CalDAV
server (Nextcloud, iCloud, Fastmail...), .ics subscriptions and, if wanted, the calendars of
evolution-data-server (GNOME Online Accounts). Without that file it reads evolution-data-server,
as before. See agenda_sources.py.

What was read is cached in $XDG_CACHE_HOME/agenda/events.json, so the menu shows it at once
(and offline) while it is read again.

  agenda.py setup           add, list or remove calendar accounts (in a terminal)
  agenda.py accounts        list the accounts, whether they connect and their calendars
  agenda.py login-google    sign in to Google in the browser with the shared client
                              (google-client.json) and add the account
  agenda.py json [Y M D]    JSON for the menu (default: today): the month of that day,
                              a dot per calendar on days with events, and that day's events
  agenda.py serve           the same for each line read on stdin, as JSON lines:
                              {"id": n, "day": "Y M D"}             show a day ("" today)
                              {"id": n, "create": {"cal", "title", "day", "all_day",
                                                   "start", "end", "location"}}
                              {"id": n, "delete": {"ref", "series"}}
                            A day is answered at once from the cache ("loading": true) and
                            again when it has been read; actions answer with "action".
"""
import calendar
import concurrent.futures
import datetime
import json
import locale
import os
import queue
import re
import sys
import threading
import time

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
import agenda_sources as sources  # noqa: E402
from agenda_sources import SourceError  # noqa: E402

MAX_EVENTS = 8  # the menu grows with the list
MAX_DOTS = 3  # dots under a day (one per calendar)
MAX_AGE = 120  # seconds before a month is read again when shown
CALENDARS_MAX_AGE = 15 * 60  # seconds before the list of calendars is read again
CACHED_RANGES = 8  # months kept in the cache file

CONFIG_DIR = os.path.join(os.environ.get("XDG_CONFIG_HOME", os.path.expanduser("~/.config")), "agenda")
CONFIG = os.path.join(CONFIG_DIR, "accounts.json")
# The Google OAuth client for everybody (made once in Google Cloud, a "Desktop app" client:
# Google doesn't take its secret as a secret). The user's copy wins over the dotfiles' one.
SHARED_CLIENT = [os.path.join(CONFIG_DIR, "google-client.json"),
                 os.path.join(os.path.dirname(os.path.realpath(__file__)), "google-client.json")]
LOGIN_TIMEOUT = 300  # seconds to wait for the sign-in in the browser
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache")), "agenda", "events.json")

# Month and day names in the system language, like the clock above the calendar
try:
    locale.setlocale(locale.LC_TIME, "")
except locale.Error:
    pass


def midnight(day):
    return datetime.datetime.combine(day, datetime.time()).astimezone()


def grid_weeks(day):
    return calendar.Calendar(firstweekday=0).monthdatescalendar(day.year, day.month)


def range_key(day):
    weeks = grid_weeks(day)
    return f"{weeks[0][0].isoformat()}/{weeks[-1][-1].isoformat()}"


def write_private(path, data):
    """Write a file only the user can read (it may hold tokens), atomically."""
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    tmp = path + ".tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write(data)
    os.replace(tmp, path)


def load_config():
    """-> (accounts, from_file). No file: evolution-data-server, like before there were accounts."""
    try:
        with open(CONFIG) as f:
            cfg = json.load(f)
        return cfg.get("accounts", []), cfg
    except FileNotFoundError:
        return [{"type": "evolution", "name": "GNOME"}], None


def save_config(cfg):
    write_private(CONFIG, json.dumps(cfg, indent=2, ensure_ascii=False) + "\n")


def ev_dump(ev):
    return dict(ev, start=ev["start"].isoformat(), end=ev["end"].isoformat())


def ev_load(ev):
    return dict(ev, start=datetime.datetime.fromisoformat(ev["start"]),
                end=datetime.datetime.fromisoformat(ev["end"]))


class Agenda:
    """The accounts, what was read from them (by month shown) and the actions on them."""

    def __init__(self):
        self.lock = threading.RLock()
        self.mtime = None
        self.accounts = []  # [(name, account, Source or None, error)]
        self.implicit = False  # no accounts.json: evolution-data-server
        self.cals = {}  # account name -> (when, [calendar])
        self.ranges = {}  # range_key -> {"t": when read, "by": {account: [event]}, "errors": {}}
        self.last_cal = ""
        self.load_cache()
        self.reload()

    # ---- accounts

    def reload(self):
        """Read accounts.json again if it changed (setup was run)."""
        try:
            mtime = os.stat(CONFIG).st_mtime
        except OSError:
            mtime = 0
        if mtime == self.mtime:
            return
        self.mtime = mtime
        accounts, cfg = load_config()
        self.implicit = cfg is None
        self.accounts = []
        for i, a in enumerate(accounts):
            name = a.get("name") or f"{a.get('type', '?')} {i + 1}"
            try:
                self.accounts.append((name, a, sources.make(a), ""))
            except SourceError as e:
                msg = "No calendar accounts: add one with 󰒓" if self.implicit else str(e)
                self.accounts.append((name, a, None, msg))
            except Exception as e:
                self.accounts.append((name, a, None, str(e)))
        names = {n for n, *_ in self.accounts}
        with self.lock:
            self.cals = {k: v for k, v in self.cals.items() if k in names}
            for r in self.ranges.values():
                r["t"] = 0  # read again with the new accounts
                r["by"] = {k: v for k, v in r["by"].items() if k in names}

    def calendars(self, name, source):
        """The calendars of an account, read again every CALENDARS_MAX_AGE."""
        when, cals = self.cals.get(name, (0, None))
        if cals is None or time.time() - when > CALENDARS_MAX_AGE:
            try:
                cals = source.calendars()
            except SourceError:
                if cals is None:
                    raise
            else:
                hide = set(self.account(name).get("hide", []))
                for c in cals:
                    c["hidden"] = c["id"] in hide or c["name"] in hide
                self.cals[name] = (time.time(), cals)
        return [c for c in cals if not c.get("hidden")]

    def account(self, name):
        return next((a for n, a, *_ in self.accounts if n == name), {})

    def source(self, name):
        for n, a, src, err in self.accounts:
            if n == name:
                if src is None:
                    raise SourceError(err)
                return src
        raise SourceError("that account isn't there anymore")

    # ---- reading

    def read(self, key):
        """Read the events of a month grid (range_key) from every account."""
        self.reload()
        first, last = (datetime.date.fromisoformat(d) for d in key.split("/"))
        start, end = midnight(first), midnight(last + datetime.timedelta(days=1))
        with self.lock:
            old = self.ranges.get(key, {"by": {}})
        by, errors = {}, {}

        def one_account(name, src):
            cals = self.calendars(name, src)
            jobs = [(c, (lambda c=c: src.events(c["id"], start, end))) for c in cals]
            out, errs = [], []
            parallel = not isinstance(src, sources.Evolution)  # GObject clients: one thread
            with concurrent.futures.ThreadPoolExecutor(max_workers=8 if parallel else 1) as pool:
                futures = [(c, pool.submit(f)) for c, f in jobs]
                for c, fut in futures:
                    try:
                        evs = fut.result()
                    except SourceError as e:
                        errs.append(f"{c['name']}: {e}")
                        evs = [ev for ev in old["by"].get(name, []) if ev["cal"] == c["id"]]
                        evs = [dict(ev) for ev in evs]
                    else:
                        for ev in evs:
                            ev.update(account=name, cal=c["id"], calendar=c["name"], color=c["color"] or "#888888",
                                      writable=c["writable"])
                    out.extend(evs)
            return out, errs

        with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, len(self.accounts))) as pool:
            futures = {name: pool.submit(one_account, name, src)
                       for name, a, src, err in self.accounts if src is not None}
            for name, a, src, err in self.accounts:
                if src is None:
                    errors[name] = err
                    continue
                try:
                    by[name], errs = futures[name].result()
                    if errs:
                        errors[name] = "; ".join(errs)
                except SourceError as e:
                    by[name] = old["by"].get(name, [])  # offline: what was read last time
                    errors[name] = str(e)
                except Exception as e:
                    by[name] = old["by"].get(name, [])
                    errors[name] = f"{type(e).__name__}: {e}"
        with self.lock:
            self.ranges[key] = {"t": time.time(), "by": by, "errors": errors}
        self.save_cache()

    def fresh(self, key):
        with self.lock:
            r = self.ranges.get(key)
            return r is not None and time.time() - r["t"] < MAX_AGE

    def stale_all(self):
        with self.lock:
            for r in self.ranges.values():
                r["t"] = 0

    # ---- cache file

    def load_cache(self):
        try:
            with open(CACHE) as f:
                c = json.load(f)
            self.ranges = {k: {"t": 0, "errors": r.get("errors", {}),
                               "by": {a: [ev_load(ev) for ev in evs] for a, evs in r["by"].items()}}
                           for k, r in c.get("ranges", {}).items()}
            self.cals = {a: (0, cals) for a, cals in c.get("calendars", {}).items()}
            self.last_cal = c.get("last_cal", "")
        except (OSError, ValueError, KeyError, TypeError):
            pass

    def save_cache(self):
        with self.lock:
            keep = sorted(self.ranges.items(), key=lambda kv: kv[1]["t"], reverse=True)[:CACHED_RANGES]
            data = {
                "ranges": {k: {"t": r["t"], "errors": r["errors"],
                               "by": {a: [ev_dump(ev) for ev in evs] for a, evs in r["by"].items()}}
                           for k, r in keep},
                "calendars": {a: cals for a, (t, cals) in self.cals.items()},
                "last_cal": self.last_cal,
            }
        try:
            write_private(CACHE, json.dumps(data, ensure_ascii=False))
        except OSError:
            pass

    # ---- actions

    def create(self, p):
        try:
            target = json.loads(p.get("cal") or "{}")
            name, cal = target["s"], target["c"]
        except (ValueError, KeyError, TypeError):
            raise SourceError("Pick a calendar")
        title = (p.get("title") or "").strip()
        if not title:
            raise SourceError("Write a title")
        try:
            day = datetime.date(*map(int, str(p.get("day", "")).split()))
        except (TypeError, ValueError):
            day = datetime.date.today()
        if p.get("all_day"):
            start, end = day, day + datetime.timedelta(days=1)
        else:
            start = parse_time(p.get("start", ""), day)
            if start is None:
                raise SourceError("Start time? (like 9:30)")
            end = parse_time(p.get("end", ""), day) if (p.get("end") or "").strip() else start + datetime.timedelta(hours=1)
            if end is None:
                raise SourceError("End time? (like 10:30)")
            if end <= start:
                end += datetime.timedelta(days=1)  # 23:00 - 1:00
        self.source(name).create(cal, {"title": title, "location": (p.get("location") or "").strip(),
                                       "all_day": bool(p.get("all_day")), "start": start, "end": end})
        self.last_cal = p["cal"]

    def delete(self, p):
        try:
            ref = json.loads(p["ref"])
            name, cal, r = ref["s"], ref["c"], ref["r"]
        except (ValueError, KeyError, TypeError):
            raise SourceError("Which event?")
        self.source(name).delete(cal, r, bool(p.get("series")))

    # ---- the menu

    def menu(self, sel, rid=0, loading=False, action=None):
        today = datetime.date.today()
        weeks = grid_weeks(sel)
        with self.lock:
            r = self.ranges.get(range_key(sel))
            events = [ev for evs in (r["by"].values() if r else []) for ev in evs]
            errors = dict(r["errors"]) if r else {}
            cals = []
            for name, a, src, err in self.accounts:
                for c in self.cals.get(name, (0, []))[1]:
                    if c.get("writable") and not c.get("hidden"):
                        cals.append({"key": json.dumps({"s": name, "c": c["id"]}, ensure_ascii=False),
                                     "name": c["name"] if len(self.accounts) == 1 else f"{c['name']} · {name}",
                                     "color": c.get("color") or "#888888"})
        cals.sort(key=lambda c: c["key"] != self.last_cal)

        grid = []
        for week in weeks:
            row = []
            for day in week:
                colors = []
                for ev in events:
                    if ev["color"] not in colors and on_day(ev, day):
                        colors.append(ev["color"])
                classes = ["cal-day"]
                if day.month != sel.month:
                    classes.append("other")
                if day == today:
                    classes.append("today")
                if day == sel:
                    classes.append("selected")
                row.append({"n": day.day, "ymd": ymd(day), "class": " ".join(classes),
                            "dots": colors[:MAX_DOTS]})
            grid.append(row)

        day_evs = sorted((ev for ev in events if on_day(ev, sel)),
                         key=lambda ev: (not ev["all_day"], ev["start"], ev["title"]))
        more = max(0, len(day_evs) - MAX_EVENTS)

        if sel == today:
            heading = "Today"
        elif sel == today + datetime.timedelta(days=1):
            heading = "Tomorrow"
        else:
            heading = sel.strftime("%A, %-d %B")

        # Changing month selects its first day (or today, in the current month)
        def month_ymd(delta):
            y, m = divmod(sel.year * 12 + sel.month - 1 + delta, 12)
            first = datetime.date(y, m + 1, 1)
            return ymd(today if (today.year, today.month) == (first.year, first.month) else first)

        error = " · ".join(f"{n}: {e}" if not (self.implicit and e.startswith("No calendar")) else e
                           for n, e in errors.items())
        return {
            "id": rid,
            "loading": loading or r is None,
            "title": sel.strftime("%B %Y"),
            "weekdays": [day.strftime("%a") for day in weeks[0]],
            "weeks": grid,
            "day": ymd(sel), "prev": month_ymd(-1), "next": month_ymd(1), "today": ymd(today),
            "heading": heading.upper(),
            "events": [event_row(ev, sel) for ev in day_evs[:MAX_EVENTS]],
            "more": f"+{more} more" if more else "",
            "error": error,
            "calendars": cals,
            "action": action,
        }


def parse_time(text, day):
    """'9', '9:30', '0930', '9.30', '9h' -> aware datetime on that day, or None."""
    m = re.fullmatch(r"\s*(\d{1,2})(?:[:.h]?(\d{2}))?h?\s*", text or "")
    if not m:
        return None
    h, mi = int(m.group(1)), int(m.group(2) or 0)
    if h > 23 or mi > 59:
        return None
    return datetime.datetime.combine(day, datetime.time(h, mi)).astimezone()


def on_day(ev, day):
    """Whether an event covers some of a day. An all-day event's end is exclusive
    (Dec 24 ends on Dec 25 00:00), and servers also return events that only touch the
    edges of the range asked for."""
    start, end = midnight(day), midnight(day + datetime.timedelta(days=1))
    if ev["end"] > ev["start"]:
        return ev["start"] < end and ev["end"] > start
    return start <= ev["start"] < end


def event_row(ev, day):
    if ev["all_day"]:
        when = "All day"
    else:
        fmt = lambda d: d.strftime("%H:%M") if d.date() == day else d.strftime("%-d %b %H:%M")
        when = fmt(ev["start"]) if ev["end"] <= ev["start"] else f"{fmt(ev['start'])} – {fmt(ev['end'])}"
    return {"title": ev["title"], "calendar": ev["calendar"], "color": ev["color"],
            "sub": " · ".join(x for x in (when, ev["location"]) if x),
            "writable": bool(ev.get("writable")), "recurring": bool(ev.get("recurring")),
            "ref": json.dumps({"s": ev.get("account", ""), "c": ev["cal"], "r": ev["ref"]}, ensure_ascii=False)}


def ymd(day):
    return f"{day.year} {day.month} {day.day}"


def parse_day(text):
    parts = str(text or "").split()
    return datetime.date(*map(int, parts)) if parts else datetime.date.today()


# ---------------------------------------------------------------- serve

def serve():
    agenda = Agenda()
    out_lock = threading.Lock()
    jobs = queue.Queue()
    current = {"id": 0, "day": datetime.date.today()}
    reading = set()  # range keys queued or being read

    def emit(action=None, rid=None):
        day = current["day"]
        msg = agenda.menu(day, current["id"] if rid is None else rid,
                          loading=range_key(day) in reading, action=action)
        with out_lock:
            print(json.dumps(msg, ensure_ascii=False), flush=True)

    def want(key):
        if key not in reading:
            reading.add(key)
            jobs.put(("read", key, None))

    def worker():
        while True:
            kind, arg, rid = jobs.get()
            if kind == "read":
                try:
                    agenda.read(arg)
                finally:
                    reading.discard(arg)
                if range_key(current["day"]) == arg:
                    emit()
                continue
            try:
                agenda.reload()
                (agenda.create if kind == "create" else agenda.delete)(arg)
                action = {"id": rid, "ok": True, "error": ""}
            except SourceError as e:
                action = {"id": rid, "ok": False, "error": str(e)}
            except Exception as e:
                action = {"id": rid, "ok": False, "error": f"{type(e).__name__}: {e}"}
            if action["ok"]:
                agenda.stale_all()
                want(range_key(current["day"]))
            emit(action)

    threading.Thread(target=worker, daemon=True).start()

    for line in sys.stdin:
        line = line.strip()
        try:
            msg = json.loads(line) if line.startswith("{") else {"day": line}
            rid = int(msg.get("id", 0))
        except (ValueError, TypeError, AttributeError):
            continue
        if "create" in msg or "delete" in msg:
            kind = "create" if "create" in msg else "delete"
            jobs.put((kind, msg[kind] if isinstance(msg[kind], dict) else {}, rid))
            continue
        try:
            day = parse_day(msg.get("day"))
        except (TypeError, ValueError):
            continue
        current.update(id=rid, day=day)
        key = range_key(day)
        if not agenda.fresh(key):
            want(key)
        emit()
    return 0


# ---------------------------------------------------------------- setup

def ask(prompt, default=""):
    try:
        v = input(f"{prompt}{f' [{default}]' if default else ''}: ").strip()
    except EOFError:
        raise SystemExit(0)
    return v or default


def open_url(url, quiet=False):
    """Open a page in the default browser (detached: it outlives the terminal). Also print
    it, in case no browser opens."""
    import shutil
    import subprocess
    print(f"   {url}", file=sys.stderr if quiet else sys.stdout)
    if shutil.which("xdg-open"):
        try:
            subprocess.Popen(["xdg-open", url], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, start_new_session=True)
            return
        except OSError:
            pass
    import webbrowser
    webbrowser.open(url)


def downloads_dir():
    import subprocess
    try:
        d = subprocess.run(["xdg-user-dir", "DOWNLOAD"], capture_output=True, text=True,
                           timeout=5).stdout.strip()
        if d and os.path.isdir(d):
            return d
    except (OSError, subprocess.TimeoutExpired):
        pass
    return os.path.expanduser("~/Downloads")


def newest_client_json(since=0):
    """The newest client_secret_*.json in Downloads (what Google Cloud downloads), or ""."""
    import glob
    files = [f for f in glob.glob(os.path.join(downloads_dir(), "client_secret*.json"))
             if os.path.getmtime(f) >= since]
    return max(files, key=os.path.getmtime) if files else ""


def read_client_json(path):
    with open(os.path.expanduser(path)) as f:
        c = json.load(f)
    c = c.get("installed") or c.get("web") or c
    return c["client_id"], c["client_secret"]


GOOGLE_STEPS = [
    ("Create a project (any name, like \"Calendar\"), and keep it selected at the top.",
     "https://console.cloud.google.com/projectcreate"),
    ("Enable the Google Calendar API.",
     "https://console.cloud.google.com/apis/library/calendar-json.googleapis.com"),
    ("Google Auth Platform -> Get started: any app name, your email, Audience: External.",
     "https://console.cloud.google.com/auth/overview"),
    ("Audience -> \"Publish app\" (In production). In Testing mode Google forgets the sign-in\n"
     "     after 7 days. It stays unverified: fine, it's only for you.",
     "https://console.cloud.google.com/auth/audience"),
    ("Create client -> Application type: Desktop app -> Create -> Download JSON.",
     "https://console.cloud.google.com/auth/clients/create"),
]


def shared_google_client():
    """The Google OAuth client that comes with the dotfiles (or the user's own copy), so
    adding a Google account is only signing in: (client_id, client_secret) or None."""
    for path in SHARED_CLIENT:
        try:
            return read_client_json(path)
        except (OSError, ValueError, KeyError):
            continue
    return None


def google_client(accounts):
    """-> (client_id, client_secret) of an OAuth client: the shared one, one already used,
    or a new one made in Google Cloud with the pages opened one by one."""
    shared = shared_google_client()
    if shared and ask("Use the shared Google client (only sign in)? (Y/n)").lower() != "n":
        return shared
    clients = {(a["client_id"], a["client_secret"]) for a in accounts
               if a.get("type") == "google" and a.get("client_id")}
    if clients and ask("Use the same Google Cloud client as your other Google account? (Y/n)").lower() != "n":
        return next(iter(clients))

    started = time.time()
    found = newest_client_json()
    if found and ask(f"Use the client file you already downloaded, {os.path.basename(found)}? (Y/n)").lower() != "n":
        return read_client_json(found)

    print("""
Google needs an OAuth client of your own (free, made once). Each step opens its page in
the browser: do it there, then come back here. "s" skips a step (already done).""")
    for i, (what, url) in enumerate(GOOGLE_STEPS, 1):
        print(f"\n  {i}. {what}")
        if ask("     Enter: open it · s: skip").lower() != "s":
            open_url(url)
    while True:
        found = newest_client_json(started)
        if found:
            print(f"\nFound {found}")
            if ask("Use it? (Y/n)").lower() != "n":
                return read_client_json(found)
        v = ask("\nEnter once the JSON is downloaded, or paste its path or the client ID")
        if not v:
            if newest_client_json(started):
                continue
            print(f"No client_secret*.json in {downloads_dir()} yet.")
            if ask("Try again? (Y/n)").lower() == "n":
                return "", ""
            continue
        if os.path.isfile(os.path.expanduser(v)):
            return read_client_json(v)
        return v, ask("Client secret")


def google_login(client_id, client_secret, say=print):
    """Sign in to Google in the browser (loopback + PKCE) -> a google account, without name."""
    import base64
    import hashlib
    import http.server
    import secrets
    import urllib.parse

    code = {}

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            q = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
            if "code" not in q and "error" not in q:
                self.send_response(404)
                self.end_headers()
                return
            code.update({k: v[0] for k, v in q.items()})
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.end_headers()
            ok = "code" in q and q.get("state", [""])[0] == state
            self.wfile.write(("<h2>Done: your calendars are in the menu. You can close this tab.</h2>"
                              if ok else "<h2>Sign-in failed.</h2>").encode())

        def log_message(self, *a):
            pass

    server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
    redirect = f"http://127.0.0.1:{server.server_port}"
    verifier = secrets.token_urlsafe(64)
    challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).decode().rstrip("=")
    state = secrets.token_urlsafe(16)
    url = sources.GOOGLE_AUTH + "?" + urllib.parse.urlencode({
        "client_id": client_id, "redirect_uri": redirect, "response_type": "code",
        "scope": sources.GOOGLE_SCOPE, "access_type": "offline", "prompt": "consent",
        "code_challenge": challenge, "code_challenge_method": "S256", "state": state,
    })
    say("Sign in to Google in the browser and allow access to the calendars (if it says the\n"
        "app isn't verified: Advanced -> Go to ...):")
    open_url(url, quiet=say is not print)
    server.timeout = LOGIN_TIMEOUT
    try:
        server.handle_request()
    finally:
        server.server_close()
    if not code:
        raise SourceError("timed out waiting for the browser")
    if code.get("state") != state or "code" not in code:
        raise SourceError("sign-in cancelled" if code.get("error") == "access_denied"
                          else f"sign-in failed ({code.get('error', 'wrong state')})")
    tokens = sources.google_token_request({
        "code": code["code"], "client_id": client_id, "client_secret": client_secret,
        "redirect_uri": redirect, "grant_type": "authorization_code", "code_verifier": verifier,
    })
    if "refresh_token" not in tokens:
        raise SourceError("Google gave no refresh token: remove the app's access in "
                          "https://myaccount.google.com/permissions and try again")
    return {"type": "google", "client_id": client_id, "client_secret": client_secret,
            "refresh_token": tokens["refresh_token"]}


def google_name(account):
    """The account's email (its primary calendar), and its calendars."""
    cals = sources.Google(account).calendars()
    return next((c["id"] for c in cals if c.get("primary")), "Google"), cals


def add_or_replace(accounts, account):
    """Add an account; one with the same name (signing in again) is replaced."""
    for i, a in enumerate(accounts):
        if a.get("name") == account["name"] and a.get("type") == account["type"]:
            accounts[i] = account
            return "replaced"
    accounts.append(account)
    return "added"


def setup_google(names, accounts):
    try:
        client_id, client_secret = google_client(accounts)
    except (OSError, ValueError, KeyError) as e:
        print("Can't read that client file:", e)
        return None
    if not client_id or not client_secret:
        print("Cancelled.")
        return None
    account = google_login(client_id, client_secret)
    primary, cals = google_name(account)
    show_calendars(cals)
    account["name"] = ask("Name for this account", primary)
    if account["name"] in names:
        print("(an account with that name: signing it in again)")
    return account


def login_google():
    """agenda.py login-google: the shared client, the browser, and the account saved.
    Prints {"ok", "name", "error"}."""
    try:
        client = shared_google_client()
        if client is None:
            raise SourceError(f"no Google client: put one in {SHARED_CLIENT[0]}")
        account = google_login(*client, say=lambda *_: None)
        account["name"], _ = google_name(account)
        accounts, cfg = load_config()
        if cfg is None:
            accounts = []  # the first account: from now on accounts.json says what is shown
        add_or_replace(accounts, account)
        save_config(dict(cfg or {}, accounts=accounts))
        print(json.dumps({"ok": True, "name": account["name"], "error": ""}))
        return 0
    except SourceError as e:
        err = str(e)
    except Exception as e:
        err = f"{type(e).__name__}: {e}"
    print(f"login-google: {err}", file=sys.stderr)
    print(json.dumps({"ok": False, "name": "", "error": err}))
    return 1


def setup_caldav(names):
    print("""
Server address, for example:
  Nextcloud   https://cloud.example.com/remote.php/dav     (app password: Settings -> Security)
  iCloud      https://caldav.icloud.com                    (app-specific password: appleid.apple.com)
  Fastmail    https://caldav.fastmail.com/dav/             (app password)
  Radicale    https://host:5232/
  (Google doesn't take passwords: use the Google option)
""")
    import getpass
    url = ask("URL")
    if not url:
        return None
    account = {"type": "caldav", "url": url, "username": ask("User")}
    try:
        password = getpass.getpass("Password: ")
    except EOFError:
        return None
    account["password"] = password
    try:
        show_calendars(sources.CalDAV(account).calendars())
    except SourceError as e:
        print("Can't read the calendars:", e)
        if ask("Save it anyway? (y/N)").lower() != "y":
            return None
    host = re.sub(r"^\w+://", "", url).split("/")[0]
    account["name"] = unique(ask("Name for this account", host), names)
    if store_secret(account["name"], password):
        del account["password"]
        account["password_command"] = ["secret-tool", "lookup", "service", "agenda", "account", account["name"]]
        print("Password saved in the keyring (secret-tool).")
    return account


def setup_ics(names):
    url = ask("\n.ics or webcal:// address")
    if not url:
        return None
    account = {"type": "ics", "url": url, "name": "", "color": ""}
    try:
        n = len(sources.Ics(account).events(None, midnight(datetime.date.today()),
                                            midnight(datetime.date.today() + datetime.timedelta(days=365))))
        print(f"OK: {n} events in the next year.")
    except SourceError as e:
        print("Can't read it:", e)
        if ask("Save it anyway? (y/N)").lower() != "y":
            return None
    account["name"] = unique(ask("Name", "Subscription"), names)
    account["color"] = ask("Color (#rrggbb)", sources.PALETTE[len(names) % len(sources.PALETTE)])
    return account


def store_secret(name, password):
    import shutil
    import subprocess
    if not shutil.which("secret-tool"):
        return False
    try:
        r = subprocess.run(["secret-tool", "store", f"--label=Calendar account {name}",
                            "service", "agenda", "account", name],
                           input=password, text=True, capture_output=True, timeout=30)
        return r.returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


def show_calendars(cals):
    print("\nCalendars:")
    for c in cals:
        print(f"  {'✎' if c['writable'] else ' '} {c['name']}")
    print()


def unique(name, names):
    base, n = name, 2
    while name in names:
        name, n = f"{base} {n}", n + 1
    return name


def describe(a):
    """Where an account reads from, without its secrets."""
    kind = a.get("type", "?")
    if kind == "google":
        return "Google Calendar"
    if kind == "caldav":
        return f"CalDAV {a.get('url', '')}" + (f" as {a['username']}" if a.get("username") else "")
    if kind == "ics":
        return f"subscription {a.get('url', '')}"
    if kind == "evolution":
        return "evolution-data-server (GNOME Online Accounts)"
    return kind


def list_accounts():
    """Connect to every account (all at once) and print it with its calendars."""
    accounts, cfg = load_config()
    if cfg is None:
        print("\nNo accounts.json: the menu shows evolution-data-server's calendars.")
    if not accounts:
        print("\nNo accounts.")
        return 0

    def check(a):
        try:
            cals = sources.make(a).calendars()
            hide = set(a.get("hide", []))
            for c in cals:
                c["hidden"] = c["id"] in hide or c["name"] in hide
            return cals, ""
        except SourceError as e:
            return None, str(e)
        except Exception as e:
            return None, f"{type(e).__name__}: {e}"

    print("\nConnecting…", end="", flush=True)
    with concurrent.futures.ThreadPoolExecutor(max_workers=len(accounts)) as pool:
        results = list(pool.map(check, accounts))
    print("\r" + " " * 12 + "\r", end="")
    ok = 0
    for i, (a, (cals, err)) in enumerate(zip(accounts, results), 1):
        print(f"\n{i}. {a.get('name', '?')}  ({a.get('type', '?')})")
        print(f"   {describe(a)}")
        if cals is None:
            print(f"   ✗ {err}")
            continue
        ok += 1
        writable = sum(1 for c in cals if c["writable"] and not c["hidden"])
        print(f"   ✓ connected: {len(cals)} calendar{'s' * (len(cals) != 1)}, {writable} you can write to")
        for c in cals:
            mark = "✎" if c["writable"] else " "
            print(f"     {mark} {c['name']}{'  (hidden)' if c['hidden'] else ''}")
    print(f"\n{ok} of {len(accounts)} account{'s' * (len(accounts) != 1)} connected.  "
          "✎ = you can add and delete events")
    return 0 if ok == len(accounts) else 1


def setup():
    os.umask(0o077)
    while True:
        accounts, cfg = load_config()
        if cfg is None:
            accounts = []
            print("\nNo accounts yet: the menu shows the calendars of evolution-data-server "
                  "(GNOME Online Accounts), if any.\nOnce you add one, it shows only the accounts "
                  "listed here (add \"GNOME / evolution\" to keep those).")
        print("\nCalendar accounts:")
        for i, a in enumerate(accounts, 1):
            print(f"  {i}. {a.get('name', '?')}  ({a.get('type')})")
        if not accounts:
            print("  (none)")
        print("\n  g  add a Google account        c  add a CalDAV account (Nextcloud, iCloud...)"
              "\n  i  add an .ics subscription     e  add GNOME / evolution-data-server"
              "\n  l  list accounts and calendars  d  remove an account"
              "\n  q  quit")
        choice = ask("\nChoice").lower()
        names = {a.get("name") for a in accounts}
        account = None
        try:
            if choice == "q" or choice == "":
                return 0
            elif choice == "g":
                account = setup_google(names, accounts)
            elif choice == "c":
                account = setup_caldav(names)
            elif choice == "i":
                account = setup_ics(names)
            elif choice == "e":
                account = {"type": "evolution", "name": unique("GNOME", names)}
            elif choice == "l":
                list_accounts()
                ask("\nEnter to go back")
            elif choice == "d" and accounts:
                n = ask("Number")
                if n.isdigit() and 1 <= int(n) <= len(accounts):
                    gone = accounts.pop(int(n) - 1)
                    if gone.get("password_command", [""])[0] == "secret-tool":
                        import subprocess
                        subprocess.run(["secret-tool", "clear", "service", "agenda",
                                        "account", gone["name"]], capture_output=True)
                    save_config(dict(cfg or {}, accounts=accounts))
                    print(f"Removed {gone.get('name')}.")
        except SourceError as e:
            print("Error:", e)
        except KeyboardInterrupt:
            print("\nCancelled.")
        if account:
            done = add_or_replace(accounts, account)
            save_config(dict(cfg or {}, accounts=accounts))
            print(f"{'Added' if done == 'added' else 'Signed in again:'} {account['name']}.")


def main(argv):
    cmd, args = (argv[1] if len(argv) > 1 else ""), argv[2:]
    if cmd == "serve":
        return serve()
    if cmd == "login-google":
        return login_google()
    if cmd == "accounts":
        return list_accounts()
    if cmd == "setup":
        try:
            return setup()
        except KeyboardInterrupt:
            return 0
    if cmd == "json":
        try:
            day = parse_day(" ".join(args))
        except (TypeError, ValueError):
            day = None
        if day:
            agenda = Agenda()
            agenda.read(range_key(day))
            print(json.dumps(agenda.menu(day), ensure_ascii=False))
            return 0
    print(__doc__.split("\n\n", 3)[3].rstrip(), file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
