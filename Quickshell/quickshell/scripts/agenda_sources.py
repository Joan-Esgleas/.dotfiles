"""Calendar sources for agenda.py: where the events come from and where new ones go.

Each account in $XDG_CONFIG_HOME/agenda/accounts.json becomes a Source:

  google     Google Calendar API, with an OAuth client of your own (agenda.py setup)
  caldav     any CalDAV server: Nextcloud, iCloud, Fastmail, Radicale, mailbox.org...
  ics        a read-only .ics/webcal subscription (holidays, Google's "secret address"...)
  evolution  the calendars of evolution-data-server (GNOME Online Accounts, GNOME Calendar)

Only the standard library is needed for google; caldav and ics also need icalendar
(python3-icalendar) and dateutil, evolution needs the evolution-data-server typelibs.

A Source gives:
  calendars()                        [{"id", "name", "color", "writable"}]
  events(cal, start, end)            [{"start", "end", "all_day", "title", "location",
                                       "recurring", "ref"}] touching start..end (aware datetimes)
  create(cal, ev)                    ev: {"title", "location", "all_day", "start", "end"}
                                     (dates for all-day events, end exclusive; else aware datetimes)
  delete(cal, ref, series)           the occurrence (or the whole series) an event's ref names
"""
import base64
import concurrent.futures
import datetime
import json
import os
import re
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
import xml.etree.ElementTree as ET

TIMEOUT = 10  # seconds for each request
PALETTE = ["#7986cb", "#33b679", "#e67c73", "#f6bf26", "#8e24aa", "#039be5", "#f4511e", "#0b8043"]


class SourceError(Exception):
    """A message for the menu ("Google: sign in again with agenda.py setup")."""


def local_tz_name():
    """The IANA name of the system time zone (Europe/Madrid), or ""."""
    tz = os.environ.get("TZ", "").lstrip(":")
    if tz and "/" in tz and not tz.startswith("/"):
        return tz
    try:
        target = os.path.realpath("/etc/localtime")
        if "zoneinfo/" in target:
            return target.split("zoneinfo/", 1)[1]
    except OSError:
        pass
    return ""


def to_local(value):
    """date / naive (floating) / aware datetime -> (aware local datetime, all_day)."""
    if not isinstance(value, datetime.datetime):
        return datetime.datetime(value.year, value.month, value.day).astimezone(), True
    return value.astimezone(), False  # naive ones are taken as local time


def http(method, url, headers=None, body=None, redirects=5):
    """-> (status, headers, body bytes, final url). Follows redirects for every method
    (urllib only does for GET), raises urllib.error.HTTPError for 4xx/5xx."""
    if isinstance(body, str):
        body = body.encode()
    for _ in range(redirects + 1):
        req = urllib.request.Request(url, data=body, method=method, headers=headers or {})
        try:
            with urllib.request.urlopen(req, timeout=TIMEOUT) as r:
                return r.status, r.headers, r.read(), url
        except urllib.error.HTTPError as e:
            location = e.headers.get("Location")
            if e.code in (301, 302, 303, 307, 308) and location:
                url = urllib.parse.urljoin(url, location)
                if e.code == 303:
                    method, body = "GET", None
                continue
            raise
    raise SourceError("too many redirects")


def http_message(e):
    if isinstance(e, urllib.error.HTTPError):
        if e.code in (401, 403):
            return "wrong user or password (or no access)"
        return f"HTTP {e.code}"
    if isinstance(e, urllib.error.URLError):
        return "offline" if isinstance(e.reason, OSError) else str(e.reason)
    if isinstance(e, TimeoutError):
        return "offline"
    return str(e) or type(e).__name__


# ---------------------------------------------------------------- iCalendar

def ics_escape(text):
    return (text.replace("\\", "\\\\").replace(";", "\\;").replace(",", "\\,")
            .replace("\r\n", "\\n").replace("\n", "\\n"))


def ics_fold(line):
    """Lines longer than 75 octets go on several lines (RFC 5545 3.1)."""
    out, cur = [], b""
    for ch in line:
        b = ch.encode()
        if len(cur) + len(b) > (75 if not out else 74):
            out.append(cur.decode())
            cur = b""
        cur += b
    out.append(cur.decode())
    return "\r\n ".join(out)


def ics_time(name, value):
    if not isinstance(value, datetime.datetime):
        return f"{name};VALUE=DATE:{value.strftime('%Y%m%d')}"
    return f"{name}:{value.astimezone(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ')}"


def vevent(ev, uid):
    """A new event as a VEVENT (times in UTC: no VTIMEZONE needed)."""
    lines = [
        "BEGIN:VEVENT",
        f"UID:{uid}",
        ics_time("DTSTAMP", datetime.datetime.now(datetime.timezone.utc)),
        ics_time("DTSTART", ev["start"]),
        ics_time("DTEND", ev["end"]),
        f"SUMMARY:{ics_escape(ev['title'])}",
    ]
    if ev.get("location"):
        lines.append(f"LOCATION:{ics_escape(ev['location'])}")
    if ev["all_day"]:
        lines.append("TRANSP:TRANSPARENT")
    lines.append("END:VEVENT")
    return "\r\n".join(ics_fold(l) for l in lines) + "\r\n"


def vcalendar(body):
    return ("BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//dotfiles//agenda.py//EN\r\n"
            + body + "END:VCALENDAR\r\n")


def _icalendar():
    try:
        import icalendar
        import dateutil.rrule  # noqa: F401
        return icalendar
    except ImportError:
        raise SourceError("needs python3-icalendar and python3-dateutil")


def _key(value):
    """Comparable form of a DTSTART/RECURRENCE-ID/EXDATE value."""
    if not isinstance(value, datetime.datetime):
        return ("d", value.isoformat())
    if value.tzinfo is None:
        return ("n", value.isoformat())
    return ("a", value.timestamp())


def _dates(component, name):
    """Every value of a list property (EXDATE, RDATE), however many lines it has."""
    prop = component.get(name)
    if prop is None:
        return []
    out = []
    for p in prop if isinstance(prop, list) else [prop]:
        for d in getattr(p, "dts", []):
            v = d.dt
            out.append(v[0] if isinstance(v, tuple) else v)  # RDATE periods: their start
    return out


def _fix_until(rule, aware):
    """dateutil wants UNTIL in UTC when DTSTART has a time zone, and without one otherwise."""
    def fix(m):
        v = m.group(1)
        if aware and not v.endswith("Z"):
            v = (v + "T235959" if len(v) == 8 else v) + "Z"
        elif not aware and v.endswith("Z"):
            v = v[:-1]
        return "UNTIL=" + v
    return re.sub(r"UNTIL=([0-9TZ]+)", fix, rule)


def _span(component):
    start = component.decoded("DTSTART")
    if "DTEND" in component:
        end = component.decoded("DTEND")
    elif "DURATION" in component:
        end = start + component.decoded("DURATION")
    else:
        end = start + datetime.timedelta(days=1) if not isinstance(start, datetime.datetime) else start
    return start, end


def expand(cal, start, end):
    """The occurrences of the events of an icalendar.Calendar touching start..end (aware):
    [(VEVENT, occurrence start, occurrence end, recurring)], starts and ends as in the file."""
    from dateutil import rrule
    masters, overrides = {}, {}
    for comp in cal.walk("VEVENT"):
        if "DTSTART" not in comp or str(comp.get("STATUS", "")).upper() == "CANCELLED" and "RECURRENCE-ID" not in comp:
            continue
        uid = str(comp.get("UID", id(comp)))
        if "RECURRENCE-ID" in comp:
            overrides.setdefault(uid, {})[_key(comp.decoded("RECURRENCE-ID"))] = comp
        else:
            masters[uid] = comp

    def touches(s, e):
        s, e = to_local(s)[0], to_local(e)[0]
        return s < end and (e > start if e > s else s >= start)

    out = []
    for uid, comp in masters.items():
        s0, e0 = _span(comp)
        length = e0 - s0
        moved = overrides.get(uid, {})
        if "RRULE" not in comp and "RDATE" not in comp:
            if touches(s0, e0):
                out.append((comp, s0, e0, False))
            continue
        is_date = not isinstance(s0, datetime.datetime)
        aware = not is_date and s0.tzinfo is not None
        dt0 = datetime.datetime(s0.year, s0.month, s0.day) if is_date else s0
        rules = comp.get("RRULE")
        rset = rrule.rruleset()
        try:
            for r in rules if isinstance(rules, list) else ([rules] if rules is not None else []):
                rset.rrule(rrule.rrulestr(_fix_until(r.to_ical().decode(), aware), dtstart=dt0))
        except (ValueError, TypeError):
            continue  # a rule dateutil can't read: skip the event, not the calendar
        rset.rdate(dt0)
        for d in _dates(comp, "RDATE"):
            if isinstance(d, datetime.datetime) == (not is_date):
                rset.rdate(d if not is_date else datetime.datetime(d.year, d.month, d.day))
        exdates = {_key(d.date() if is_date and isinstance(d, datetime.datetime) else d)
                   for d in _dates(comp, "EXDATE")}

        def bound(x):
            return x if aware else x.astimezone().replace(tzinfo=None)

        lo = bound(start) - length - datetime.timedelta(days=1)
        for occ in rset.between(lo, bound(end), inc=True):
            occ = occ.date() if is_date else occ
            k = _key(occ)
            if k in exdates or k in moved:
                continue
            if touches(occ, occ + length):
                out.append((comp, occ, occ + length, True))
    for uid, comps in overrides.items():
        for comp in comps.values():
            if str(comp.get("STATUS", "")).upper() == "CANCELLED":
                continue
            s, e = _span(comp)
            if touches(s, e):
                out.append((comp, s, e, True))
    return out


def ical_events(text, start, end):
    """Events of an iCalendar text, as Source.events gives them (ref: uid and occurrence)."""
    ical = _icalendar()
    try:
        cal = ical.Calendar.from_ical(text)
    except Exception as e:
        raise SourceError(f"bad calendar data ({e})")
    events = []
    for comp, s, e, recurring in expand(cal, start, end):
        ls, all_day = to_local(s)
        le = to_local(e)[0]
        rid = ""
        if recurring:
            rid = s.isoformat() if not isinstance(s, datetime.datetime) or s.tzinfo is None \
                else s.astimezone(datetime.timezone.utc).isoformat()
        events.append({
            "start": ls, "end": max(ls, le), "all_day": all_day,
            "title": str(comp.get("SUMMARY", "")) or "(No title)",
            "location": str(comp.get("LOCATION", "")),
            "recurring": recurring,
            "ref": {"uid": str(comp.get("UID", "")), "rid": rid},
        })
    return events


# ---------------------------------------------------------------- Google

GOOGLE_AUTH = "https://accounts.google.com/o/oauth2/v2/auth"
GOOGLE_TOKEN = "https://oauth2.googleapis.com/token"
GOOGLE_API = "https://www.googleapis.com/calendar/v3"
GOOGLE_SCOPE = "https://www.googleapis.com/auth/calendar"


def google_token_request(fields):
    body = urllib.parse.urlencode(fields)
    try:
        _, _, data, _ = http("POST", GOOGLE_TOKEN,
                             {"Content-Type": "application/x-www-form-urlencoded"}, body)
    except urllib.error.HTTPError as e:
        try:
            err = json.loads(e.read()).get("error", "")
        except Exception:
            err = ""
        if err in ("invalid_grant", "invalid_client", "unauthorized_client"):
            raise SourceError("sign in again")
        raise SourceError(http_message(e))
    return json.loads(data)


class Google:
    """Google Calendar (API v3). The account has client_id, client_secret and refresh_token."""

    def __init__(self, account):
        self.account = account
        self.access, self.expires = "", 0

    def token(self):
        if time.time() < self.expires - 60:
            return self.access
        a = self.account
        t = google_token_request({"client_id": a["client_id"], "client_secret": a["client_secret"],
                                  "refresh_token": a["refresh_token"], "grant_type": "refresh_token"})
        self.access, self.expires = t["access_token"], time.time() + t.get("expires_in", 3600)
        return self.access

    def api(self, method, path, params=None, body=None):
        url = GOOGLE_API + path + ("?" + urllib.parse.urlencode(params) if params else "")
        headers = {"Authorization": "Bearer " + self.token()}
        if body is not None:
            headers["Content-Type"] = "application/json"
            body = json.dumps(body)
        try:
            _, _, data, _ = http(method, url, headers, body)
        except urllib.error.HTTPError as e:
            if e.code == 410 and method == "DELETE":
                return {}  # already deleted
            try:
                msg = json.loads(e.read())["error"]["message"]
            except Exception:
                msg = http_message(e)
            if e.code == 403 and ("has not been used" in msg or "disabled" in msg):
                msg = ("enable the Google Calendar API in your Google Cloud project: "
                       "console.cloud.google.com/apis/library/calendar-json.googleapis.com")
            raise SourceError(msg)
        except (urllib.error.URLError, TimeoutError, OSError) as e:
            raise SourceError(http_message(e))
        return json.loads(data) if data else {}

    def pages(self, path, params):
        params = dict(params)
        while True:
            page = self.api("GET", path, params)
            yield from page.get("items", [])
            if not page.get("nextPageToken"):
                return
            params["pageToken"] = page["nextPageToken"]

    def calendars(self):
        out = []
        for c in self.pages("/users/me/calendarList", {"minAccessRole": "reader"}):
            if not c.get("selected") and not c.get("primary"):
                continue  # unchecked in Google Calendar
            out.append({"id": c["id"], "name": c.get("summaryOverride") or c.get("summary", c["id"]),
                        "color": c.get("backgroundColor", ""), "primary": bool(c.get("primary")),
                        "writable": c.get("accessRole") in ("owner", "writer")})
        out.sort(key=lambda c: not c["primary"])
        return out

    def events(self, cal, start, end):
        events = []
        params = {"timeMin": start.isoformat(), "timeMax": end.isoformat(), "singleEvents": "true",
                  "maxResults": "2500"}
        for e in self.pages(f"/calendars/{urllib.parse.quote(cal, safe='')}/events", params):
            if e.get("status") == "cancelled" or "start" not in e:
                continue
            if "date" in e["start"]:
                s = datetime.date.fromisoformat(e["start"]["date"])
                en = datetime.date.fromisoformat(e["end"]["date"])
            else:
                s = datetime.datetime.fromisoformat(e["start"]["dateTime"])
                en = datetime.datetime.fromisoformat(e["end"]["dateTime"])
            ls, all_day = to_local(s)
            events.append({
                "start": ls, "end": max(ls, to_local(en)[0]), "all_day": all_day,
                "title": e.get("summary") or "(No title)", "location": e.get("location", ""),
                "recurring": "recurringEventId" in e,
                "ref": {"id": e["id"], "series": e.get("recurringEventId", "")},
            })
        return events

    def create(self, cal, ev):
        def when(v):
            if not isinstance(v, datetime.datetime):
                return {"date": v.isoformat()}
            w = {"dateTime": v.isoformat()}
            if local_tz_name():
                w["timeZone"] = local_tz_name()
            return w
        body = {"summary": ev["title"], "start": when(ev["start"]), "end": when(ev["end"])}
        if ev.get("location"):
            body["location"] = ev["location"]
        if ev["all_day"]:
            body["transparency"] = "transparent"
        self.api("POST", f"/calendars/{urllib.parse.quote(cal, safe='')}/events", body=body)

    def delete(self, cal, ref, series):
        event = ref["series"] if series and ref.get("series") else ref["id"]
        self.api("DELETE", f"/calendars/{urllib.parse.quote(cal, safe='')}/events/"
                 f"{urllib.parse.quote(event, safe='')}")


# ---------------------------------------------------------------- CalDAV

NS = {"D": "DAV:", "C": "urn:ietf:params:xml:ns:caldav", "A": "http://apple.com/ns/ical/"}


def _props(xml_bytes, base):
    """A multistatus answer -> {absolute href: <prop> elements with status 200}."""
    try:
        root = ET.fromstring(xml_bytes)
    except ET.ParseError as e:
        raise SourceError(f"bad server answer ({e})")
    out = {}
    for resp in root.findall("D:response", NS):
        href = resp.findtext("D:href", "", NS).strip()
        props = []
        for ps in resp.findall("D:propstat", NS):
            if " 200 " in (ps.findtext("D:status", "", NS) + " "):
                props.extend(ps.findall("D:prop", NS))
        out[urllib.parse.urljoin(base, href)] = props
    return out


def _find(props, path):
    for p in props:
        el = p.find(path, NS)
        if el is not None:
            return el
    return None


class CalDAV:
    """A CalDAV account: url (the server, the principal or a calendar), username and
    password (or password_command, whose output is the password)."""

    def __init__(self, account):
        self.account = account
        self._auth = None

    def auth(self):
        if self._auth is None:
            a = self.account
            password = a.get("password", "")
            if a.get("password_command"):
                import subprocess
                cmd = a["password_command"]
                password = subprocess.run(cmd, shell=isinstance(cmd, str), capture_output=True,
                                          text=True, timeout=10).stdout.rstrip("\n")
            cred = f"{a.get('username', '')}:{password}".encode()
            self._auth = "Basic " + base64.b64encode(cred).decode()
        return self._auth

    def request(self, method, url, body=None, depth=None, headers=None):
        h = {"Authorization": self.auth()}
        if body is not None:
            h["Content-Type"] = ('text/calendar; charset="utf-8"' if method == "PUT"
                                 else 'application/xml; charset="utf-8"')
        if depth is not None:
            h["Depth"] = str(depth)
        h.update(headers or {})
        try:
            return http(method, url, h, body)
        except urllib.error.HTTPError as e:
            if e.code == 401:
                self._auth = None
            raise SourceError(http_message(e))
        except (urllib.error.URLError, TimeoutError, OSError) as e:
            raise SourceError(http_message(e))

    def propfind(self, url, props, depth):
        body = ('<?xml version="1.0" encoding="utf-8"?><D:propfind xmlns:D="DAV:" '
                'xmlns:C="urn:ietf:params:xml:ns:caldav" xmlns:A="http://apple.com/ns/ical/">'
                f'<D:prop>{props}</D:prop></D:propfind>')
        _, _, data, final = self.request("PROPFIND", url, body, depth)
        return _props(data, final), final

    def calendars(self):
        url = self.account["url"]
        want = ("<D:resourcetype/><D:displayname/><A:calendar-color/><D:current-user-privilege-set/>"
                "<C:supported-calendar-component-set/>")
        found, base = self.propfind(url, "<D:current-user-principal/><C:calendar-home-set/>" + want, 0)
        props = next(iter(found.values()), [])
        home = None
        if _find(props, "D:resourcetype/C:calendar") is not None:
            listing = found  # the url is a calendar
        else:
            el = _find(props, "C:calendar-home-set/D:href")
            if el is None:
                el = _find(props, "D:current-user-principal/D:href")
                if el is None:
                    raise SourceError("no calendars found at that address")
                principal = urllib.parse.urljoin(base, el.text.strip())
                found, base = self.propfind(principal, "<C:calendar-home-set/>", 0)
                el = _find(next(iter(found.values()), []), "C:calendar-home-set/D:href")
                if el is None:
                    raise SourceError("no calendars found at that address")
            home = urllib.parse.urljoin(base, el.text.strip())
            listing, _ = self.propfind(home, want, 1)
        out = []
        for i, (href, props) in enumerate(sorted(listing.items())):
            if _find(props, "D:resourcetype/C:calendar") is None:
                continue
            comps = _find(props, "C:supported-calendar-component-set")
            if comps is not None and len(comps) and not any(
                    c.get("name") == "VEVENT" for c in comps.findall("C:comp", NS)):
                continue  # tasks only
            privs = _find(props, "D:current-user-privilege-set")
            writable = privs is None or any(
                privs.find(f"D:privilege/D:{p}", NS) is not None for p in ("write", "write-content", "all"))
            name = (_find(props, "D:displayname").text or "").strip() if _find(props, "D:displayname") is not None else ""
            color = _find(props, "A:calendar-color")
            color = (color.text or "").strip()[:7] if color is not None else ""
            out.append({"id": href, "name": name or urllib.parse.unquote(href.rstrip("/").rsplit("/", 1)[-1]),
                        "color": color or PALETTE[len(out) % len(PALETTE)], "writable": writable})
        return out

    def objects(self, cal, start, end):
        """{href: (etag, iCalendar text)} of the objects with events in start..end."""
        utc = lambda d: d.astimezone(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
        body = ('<?xml version="1.0" encoding="utf-8"?>'
                '<C:calendar-query xmlns:D="DAV:" xmlns:C="urn:ietf:params:xml:ns:caldav">'
                '<D:prop><D:getetag/><C:calendar-data/></D:prop>'
                '<C:filter><C:comp-filter name="VCALENDAR"><C:comp-filter name="VEVENT">'
                f'<C:time-range start="{utc(start)}" end="{utc(end)}"/>'
                '</C:comp-filter></C:comp-filter></C:filter></C:calendar-query>')
        _, _, data, final = self.request("REPORT", cal, body, 1)
        out = {}
        for href, props in _props(data, final).items():
            text = _find(props, "C:calendar-data")
            if text is not None and text.text:
                etag = _find(props, "D:getetag")
                out[href] = ((etag.text or "") if etag is not None else "", text.text)
        return out

    def events(self, cal, start, end):
        events = []
        for href, (etag, text) in self.objects(cal, start, end).items():
            for ev in ical_events(text, start, end):
                ev["ref"]["href"] = href
                events.append(ev)
        return events

    def create(self, cal, ev):
        uid = str(uuid.uuid4())
        href = cal.rstrip("/") + "/" + uid + ".ics"
        self.request("PUT", href, vcalendar(vevent(ev, uid)), headers={"If-None-Match": "*"})

    def delete(self, cal, ref, series):
        href = ref["href"]
        if series or not ref.get("rid"):
            self.request("DELETE", href)
            return
        # One occurrence: an EXDATE in the series, without the changed copy of it (if any)
        ical = _icalendar()
        _, headers, data, _ = self.request("GET", href)
        obj = ical.Calendar.from_ical(data)
        rid = ref["rid"]
        rid = (datetime.datetime.fromisoformat(rid) if "T" in rid else datetime.date.fromisoformat(rid))
        master = None
        for comp in list(obj.subcomponents):
            if comp.name != "VEVENT" or str(comp.get("UID", "")) != ref["uid"]:
                continue
            if "RECURRENCE-ID" in comp:
                if _key(comp.decoded("RECURRENCE-ID")) == _key(rid):
                    obj.subcomponents.remove(comp)
            else:
                master = comp
        if master is None:
            raise SourceError("can't find the series of that event")
        s0 = master.decoded("DTSTART")
        if isinstance(s0, datetime.datetime) and s0.tzinfo is not None and isinstance(rid, datetime.datetime):
            rid = rid.astimezone(s0.tzinfo)
        master.add("EXDATE", rid)
        etag = headers.get("ETag")
        self.request("PUT", href, obj.to_ical().decode(), headers={"If-Match": etag} if etag else None)


# ---------------------------------------------------------------- .ics subscription

class Ics:
    """A read-only calendar from a URL (webcal:// works). Downloaded at most every 15 min."""

    MAX_AGE = 15 * 60

    def __init__(self, account):
        self.account = account
        self.url = re.sub(r"^webcals?://", "https://", account["url"])
        self.text, self.fetched = None, 0

    def calendars(self):
        return [{"id": self.url, "name": self.account.get("name", "Calendar"),
                 "color": self.account.get("color", ""), "writable": False}]

    def events(self, cal, start, end):
        if self.text is None or time.time() - self.fetched > self.MAX_AGE:
            try:
                _, _, data, _ = http("GET", self.url, {"User-Agent": "agenda.py"})
            except Exception as e:
                if self.text is None:
                    raise SourceError(http_message(e))
            else:
                self.text, self.fetched = data, time.time()
        return ical_events(self.text, start, end)

    def create(self, cal, ev):
        raise SourceError("this calendar is read-only")

    delete = create


# ---------------------------------------------------------------- evolution-data-server

class Evolution:
    """The enabled calendars of evolution-data-server, opened once and kept open."""

    CONNECT_TIMEOUT = 3  # seconds to wait for each calendar to open
    RETRY_AFTER = 60  # seconds before trying again a calendar that didn't open

    def __init__(self, account):
        try:
            import gi
            gi.require_version("EDataServer", "1.2")
            gi.require_version("ECal", "2.0")
            gi.require_version("ICalGLib", "3.0")
            from gi.repository import ECal, EDataServer, ICalGLib
        except (ImportError, ValueError):
            raise SourceError("evolution-data-server isn't installed")
        self.ECal, self.EDataServer, self.ICalGLib = ECal, EDataServer, ICalGLib
        self.registry = EDataServer.SourceRegistry.new_sync(None)
        self.clients = {}  # source uid -> (source, client)
        self.failed = {}  # source uid -> when it didn't open

    def connect(self, source):
        try:
            return self.ECal.Client.connect_sync(source, self.ECal.ClientSourceType.EVENTS,
                                                 self.CONNECT_TIMEOUT, None)
        except Exception:
            return None  # offline or broken account: show the rest

    def update(self):
        sources = self.registry.list_enabled(self.EDataServer.SOURCE_EXTENSION_CALENDAR)
        uids = {s.get_uid() for s in sources}
        for uid in list(self.clients):
            if uid not in uids:
                del self.clients[uid]
        now = time.monotonic()
        new = [s for s in sources if s.get_uid() not in self.clients
               and now - self.failed.get(s.get_uid(), -self.RETRY_AFTER) >= self.RETRY_AFTER]
        if new:
            # Opening waits up to CONNECT_TIMEOUT for the account to be online: all at once
            with concurrent.futures.ThreadPoolExecutor(max_workers=len(new)) as pool:
                for source, client in zip(new, pool.map(self.connect, new)):
                    if client is not None:
                        self.clients[source.get_uid()] = (source, client)
                        self.failed.pop(source.get_uid(), None)
                    else:
                        self.failed[source.get_uid()] = now

    def calendars(self):
        self.update()
        out = []
        for uid, (source, client) in self.clients.items():
            ext = source.get_extension(self.EDataServer.SOURCE_EXTENSION_CALENDAR)
            out.append({"id": uid, "name": source.get_display_name(), "color": ext.get_color() or "",
                        "writable": not client.is_readonly()})
        return out

    def time(self, t):
        if t.is_date():
            return datetime.date(t.get_year(), t.get_month(), t.get_day())
        zone = t.get_timezone()
        if zone is None and not t.is_utc():
            return datetime.datetime(t.get_year(), t.get_month(), t.get_day(),
                                     t.get_hour(), t.get_minute(), t.get_second())
        return datetime.datetime.fromtimestamp(t.as_timet_with_zone(zone)).astimezone()

    def events(self, cal, start, end):
        if cal not in self.clients:
            raise SourceError("calendar not open")
        client = self.clients[cal][1]
        events = []

        def add(icomp, istart, iend, *_):
            s = self.time(istart)
            ls, all_day = to_local(s)
            le = to_local(self.time(iend))[0] if iend else ls
            rid = icomp.get_recurrenceid()
            recurring = rid is not None and not rid.is_null_time()
            events.append({
                "start": ls, "end": max(ls, le), "all_day": all_day,
                "title": icomp.get_summary() or "(No title)", "location": icomp.get_location() or "",
                "recurring": recurring,
                "ref": {"uid": icomp.get_uid(), "rid": rid.as_ical_string() if recurring else ""},
            })
            return True

        try:
            client.generate_instances_sync(int(start.timestamp()), int(end.timestamp()), None, add, None)
        except Exception as e:
            del self.clients[cal]  # gone (evolution-data-server restarted?): reopen next time
            raise SourceError(str(e))
        return events

    def client(self, cal):
        self.update()
        if cal not in self.clients:
            raise SourceError("calendar not open")
        return self.clients[cal][1]

    def create(self, cal, ev):
        icomp = self.ICalGLib.Component.new_from_string(vevent(ev, str(uuid.uuid4())))
        try:
            self.client(cal).create_object_sync(icomp, self.ECal.OperationFlags.NONE, None)
        except Exception as e:
            raise SourceError(getattr(e, "message", str(e)))

    def delete(self, cal, ref, series):
        rid = ref.get("rid") or None
        mod = self.ECal.ObjModType.ALL if series or not rid else self.ECal.ObjModType.THIS
        try:
            self.client(cal).remove_object_sync(ref["uid"], None if series else rid, mod,
                                                self.ECal.OperationFlags.NONE, None)
        except Exception as e:
            raise SourceError(getattr(e, "message", str(e)))


TYPES = {"google": Google, "caldav": CalDAV, "ics": Ics, "evolution": Evolution}


def make(account):
    kind = account.get("type", "")
    if kind not in TYPES:
        raise SourceError(f"unknown type {kind!r}")
    return TYPES[kind](account)
