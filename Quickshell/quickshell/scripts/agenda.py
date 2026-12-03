#!/usr/bin/env python3
"""Calendar backend for the calendar menu (Quickshell): month grid and events from evolution-data-server.

GNOME Calendar (also the flatpak) and GNOME Online Accounts keep their calendars in
evolution-data-server, which syncs them (Google, CalDAV, ...) in the background:
this only reads what it already has.

  agenda.py json [Y M D]    JSON for the menu (default: today): the month of that day,
                              a dot per calendar on days with events, and that day's events
  agenda.py serve           the same, as a JSON line for each "Y M D" line read on stdin
                              ("" for today), keeping the calendars open between them:
                              opening them is what takes seconds
"""
import calendar
import concurrent.futures
import datetime
import json
import locale
import os
import sys
import time

MAX_EVENTS = 8  # the menu grows with the list
MAX_DOTS = 3  # dots under a day (one per calendar)
CONNECT_TIMEOUT = 3  # seconds to wait for each calendar to open
RETRY_AFTER = 60  # seconds before trying again a calendar that didn't open

# Month and day names in the system language, like the clock above the calendar
try:
    locale.setlocale(locale.LC_TIME, "")
except locale.Error:
    pass


def local_dt(t):
    """ICalGLib.Time -> (aware local datetime, all_day)."""
    if t.is_date():
        d = datetime.datetime(t.get_year(), t.get_month(), t.get_day())
        return d.astimezone(), True
    zone = t.get_timezone()
    if zone is None and not t.is_utc():
        # Floating time ("at 10:00 wherever you are"): it is already local
        d = datetime.datetime(t.get_year(), t.get_month(), t.get_day(),
                              t.get_hour(), t.get_minute(), t.get_second())
        return d.astimezone(), False
    return datetime.datetime.fromtimestamp(t.as_timet_with_zone(zone)).astimezone(), False


def midnight(day):
    return datetime.datetime.combine(day, datetime.time()).astimezone()


class Calendars:
    """The enabled calendars of evolution-data-server, opened once and kept open."""

    def __init__(self):
        import gi
        gi.require_version("EDataServer", "1.2")
        gi.require_version("ECal", "2.0")
        gi.require_version("ICalGLib", "3.0")
        from gi.repository import ECal, EDataServer
        self.ECal, self.EDataServer = ECal, EDataServer
        self.registry = EDataServer.SourceRegistry.new_sync(None)
        self.clients = {}  # source uid -> (source, client)
        self.failed = {}  # source uid -> when it didn't open

    def connect(self, source):
        try:
            return self.ECal.Client.connect_sync(source, self.ECal.ClientSourceType.EVENTS,
                                                 CONNECT_TIMEOUT, None)
        except Exception:
            return None  # offline or broken account: show the rest

    def update(self):
        """Open the calendars enabled since the last time, forget the disabled ones."""
        sources = self.registry.list_enabled(self.EDataServer.SOURCE_EXTENSION_CALENDAR)
        uids = {s.get_uid() for s in sources}
        for uid in list(self.clients):
            if uid not in uids:
                del self.clients[uid]
        now = time.monotonic()
        new = [s for s in sources if s.get_uid() not in self.clients
               and now - self.failed.get(s.get_uid(), -RETRY_AFTER) >= RETRY_AFTER]
        if not new:
            return
        # Opening a calendar waits up to CONNECT_TIMEOUT for its account to be online, even
        # when it then works offline from its cache: open them all at once, not one by one
        with concurrent.futures.ThreadPoolExecutor(max_workers=len(new)) as pool:
            for source, client in zip(new, pool.map(self.connect, new)):
                if client is not None:
                    self.clients[source.get_uid()] = (source, client)
                    self.failed.pop(source.get_uid(), None)
                else:
                    self.failed[source.get_uid()] = now

    def events(self, first, last):
        """Every event instance touching the days first..last (dates, inclusive)."""
        self.update()
        start, end = midnight(first), midnight(last + datetime.timedelta(days=1))
        events = []
        for uid, (source, client) in list(self.clients.items()):
            ext = source.get_extension(self.EDataServer.SOURCE_EXTENSION_CALENDAR)

            def add(icomp, istart, iend, *_):
                s, all_day = local_dt(istart)
                e = local_dt(iend)[0] if iend else s
                events.append({
                    "start": s, "end": max(s, e), "all_day": all_day,
                    "title": icomp.get_summary() or "(No title)",
                    "location": icomp.get_location() or "",
                    "calendar": source.get_display_name(),
                    "color": ext.get_color() or "#888888",
                })
                return True

            try:
                client.generate_instances_sync(int(start.timestamp()), int(end.timestamp()),
                                               None, add, None)
            except Exception:
                del self.clients[uid]  # gone (evolution-data-server restarted?): reopen next time
        return events


def on_day(ev, day):
    """Whether an event covers some of a day. An all-day event's end is exclusive
    (Dec 24 ends on Dec 25 00:00), and evolution-data-server also returns events that only
    touch the edges of the range asked for."""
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
            "sub": " · ".join(x for x in (when, ev["location"]) if x)}


def ymd(day):
    return f"{day.year} {day.month} {day.day}"


_calendars = None


def menu_json(sel):
    global _calendars
    today = datetime.date.today()
    weeks = calendar.Calendar(firstweekday=0).monthdatescalendar(sel.year, sel.month)
    try:
        if _calendars is None:
            _calendars = Calendars()
        events = _calendars.events(weeks[0][0], weeks[-1][-1])
        error = ""
    except Exception as e:  # no evolution-data-server, missing typelibs...
        events, error = [], f"Can't read calendars: {e}"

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
                     key=lambda ev: (not ev["all_day"], ev["start"]))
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

    return json.dumps({
        "title": sel.strftime("%B %Y"),
        "weekdays": [day.strftime("%a") for day in weeks[0]],
        "weeks": grid,
        "prev": month_ymd(-1), "next": month_ymd(1), "today": ymd(today),
        "heading": heading.upper(),
        "events": [event_row(ev, sel) for ev in day_evs[:MAX_EVENTS]],
        "more": f"+{more} more" if more else "",
        "error": error,
    }, ensure_ascii=False)


def parse_day(args):
    return datetime.date(*map(int, args)) if args else datetime.date.today()


def main(argv):
    cmd, args = (argv[1] if len(argv) > 1 else ""), argv[2:]
    if cmd == "serve":
        for line in sys.stdin:
            try:
                day = parse_day(line.split())
            except (TypeError, ValueError):
                continue
            print(menu_json(day), flush=True)
        return 0
    try:
        day = parse_day(args)
    except (TypeError, ValueError):
        cmd = ""
    if cmd == "json":
        print(menu_json(day))
    else:
        print(__doc__.split("\n\n", 2)[2].rstrip(), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
