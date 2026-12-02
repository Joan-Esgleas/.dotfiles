#!/usr/bin/env python3
"""Weather for the eww calendar menu, from Open-Meteo (free, no account or API key).

The place is chosen from the menu (search box) and kept in
$XDG_STATE_HOME/eww/weather-location.json; the forecast is cached for 15 minutes in
$XDG_CACHE_HOME/eww/weather.json.

  weather.py json              JSON for the menu from the cache (no network: instant)
  weather.py refresh [force]   download the forecast if the cache is old (or always) and
                               send it to the open menu
  weather.py search < text     look the text (one line on stdin) up and list the places found
  weather.py set <n>           use place n of the last search
"""
import datetime
import json
import locale
import os
import subprocess
import sys
import time
import urllib.parse
import urllib.request

EWW_DIR = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))
STATE = os.path.join(os.environ.get("XDG_STATE_HOME", os.path.expanduser("~/.local/state")), "eww")
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache")), "eww")
LOCATION = os.path.join(STATE, "weather-location.json")
FORECAST = os.path.join(CACHE, "weather.json")
RESULTS = os.path.join(CACHE, "weather-search.json")
MAX_AGE = 15 * 60  # seconds before the forecast is downloaded again
DAYS = 5
TIMEOUT = 8

try:
    locale.setlocale(locale.LC_TIME, "")  # day names in the system language, like the calendar
except locale.Error:
    pass

# WMO weather codes -> (description, day icon, night icon), Nerd Font (Material Design) glyphs
SUN, MOON = chr(0xF0599), chr(0xF0594)
PARTLY, PARTLY_NIGHT = chr(0xF0595), chr(0xF0F31)
CLOUDY, FOG, RAIN, POURING = chr(0xF0590), chr(0xF0591), chr(0xF0597), chr(0xF0596)
SNOW, SLEET, STORM, HAIL = chr(0xF0598), chr(0xF067F), chr(0xF0593), chr(0xF0592)
CODES = {
    0: ("Clear", SUN, MOON), 1: ("Mainly clear", SUN, MOON),
    2: ("Partly cloudy", PARTLY, PARTLY_NIGHT), 3: ("Overcast", CLOUDY, CLOUDY),
    45: ("Fog", FOG, FOG), 48: ("Freezing fog", FOG, FOG),
    51: ("Light drizzle", RAIN, RAIN), 53: ("Drizzle", RAIN, RAIN), 55: ("Heavy drizzle", RAIN, RAIN),
    56: ("Freezing drizzle", SLEET, SLEET), 57: ("Freezing drizzle", SLEET, SLEET),
    61: ("Light rain", RAIN, RAIN), 63: ("Rain", RAIN, RAIN), 65: ("Heavy rain", POURING, POURING),
    66: ("Freezing rain", SLEET, SLEET), 67: ("Freezing rain", SLEET, SLEET),
    71: ("Light snow", SNOW, SNOW), 73: ("Snow", SNOW, SNOW), 75: ("Heavy snow", SNOW, SNOW),
    77: ("Snow grains", SNOW, SNOW),
    80: ("Light showers", RAIN, RAIN), 81: ("Showers", POURING, POURING),
    82: ("Violent showers", POURING, POURING),
    85: ("Snow showers", SNOW, SNOW), 86: ("Snow showers", SNOW, SNOW),
    95: ("Thunderstorm", STORM, STORM), 96: ("Thunderstorm, hail", HAIL, HAIL),
    99: ("Thunderstorm, hail", HAIL, HAIL),
}
HUMIDITY, WIND, UMBRELLA = chr(0xF058E), chr(0xF059D), chr(0xF054A)


def load(path, default=None):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def save(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(data, f)
    os.replace(tmp, path)


def get(url, params):
    req = urllib.request.Request(url + "?" + urllib.parse.urlencode(params),
                                 headers={"User-Agent": "eww-weather"})
    with urllib.request.urlopen(req, timeout=TIMEOUT) as r:
        return json.load(r)


def eww_update(**values):
    args = [f"{k}={v if isinstance(v, str) else json.dumps(v, ensure_ascii=False)}"
            for k, v in values.items()]
    subprocess.run(["eww", "-c", EWW_DIR, "update", *args],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def place_name(r):
    return ", ".join(x for x in (r.get("name"), r.get("admin1"), r.get("country")) if x)


def code_info(code, day=True):
    desc, d, n = CODES.get(code, ("Unknown", CLOUDY, CLOUDY))
    return desc, (d if day else n)


def menu_json(error=""):
    loc = load(LOCATION)
    out = {"has_location": bool(loc), "place": loc["short"] if loc else "", "place_full": "",
           "icon": "", "temp": "", "desc": "", "feels": "", "details": "", "days": [],
           "updated": "", "error": error}
    if not loc:
        return out
    out["place_full"] = loc["name"]
    fc = load(FORECAST)
    if not fc or fc.get("key") != loc["key"]:
        out["updated"] = "Loading…" if not error else ""
        return out

    cur, daily = fc["data"]["current"], fc["data"]["daily"]
    desc, icon = code_info(cur["weather_code"], cur.get("is_day", 1) == 1)
    out.update({
        "icon": icon,
        "temp": f"{round(cur['temperature_2m'])}°",
        "desc": desc,
        "feels": f"Feels like {round(cur['apparent_temperature'])}°",
        "details": f"{HUMIDITY} {cur['relative_humidity_2m']}%   {WIND} {round(cur['wind_speed_10m'])} km/h",
        "updated": "Updated " + time.strftime("%H:%M", time.localtime(fc["time"])),
    })
    today = datetime.date.fromisoformat(daily["time"][0])
    for i, day in enumerate(daily["time"][:DAYS]):
        d = datetime.date.fromisoformat(day)
        rain = (daily.get("precipitation_probability_max") or [None] * DAYS)[i]
        out["days"].append({
            "name": "Today" if d == today else d.strftime("%a"),
            "icon": code_info(daily["weather_code"][i])[1],
            "desc": code_info(daily["weather_code"][i])[0],
            "max": f"{round(daily['temperature_2m_max'][i])}°",
            "min": f"{round(daily['temperature_2m_min'][i])}°",
            "rain": f"{UMBRELLA} {rain}%" if rain else "",
        })
    return out


def refresh(force=False):
    loc = load(LOCATION)
    fc = load(FORECAST)
    if not loc:
        eww_update(weather=menu_json())
        return
    fresh = fc and fc.get("key") == loc["key"] and time.time() - fc.get("time", 0) < MAX_AGE
    if fresh and not force:
        eww_update(weather=menu_json())
        return
    try:
        data = get("https://api.open-meteo.com/v1/forecast", {
            "latitude": loc["lat"], "longitude": loc["lon"], "timezone": "auto",
            "forecast_days": DAYS, "wind_speed_unit": "kmh",
            "current": "temperature_2m,apparent_temperature,relative_humidity_2m,"
                       "weather_code,wind_speed_10m,is_day",
            "daily": "weather_code,temperature_2m_max,temperature_2m_min,"
                     "precipitation_probability_max",
        })
        save(FORECAST, {"key": loc["key"], "time": time.time(), "data": data})
        eww_update(weather=menu_json())
    except Exception as e:  # offline: keep showing the cached forecast
        eww_update(weather=menu_json(error=f"Can't update: {getattr(e, 'reason', e)}"))


def search(text):
    text = " ".join(text.split())
    if not text:
        return
    eww_update(weather_results=[{"i": -1, "name": "Searching…"}])
    try:
        found = get("https://geocoding-api.open-meteo.com/v1/search",
                    {"name": text, "count": 6, "language": "en", "format": "json"})
        results = [{"i": i, "name": place_name(r), "short": r.get("name", ""),
                    "lat": r["latitude"], "lon": r["longitude"]}
                   for i, r in enumerate(found.get("results") or [])]
    except Exception as e:
        eww_update(weather_results=[{"i": -1, "name": f"Search failed: {getattr(e, 'reason', e)}"}])
        return
    save(RESULTS, results)
    eww_update(weather_results=results or [{"i": -1, "name": f"Nothing found for “{text}”"}])


def set_place(n):
    results = load(RESULTS, [])
    if not 0 <= n < len(results):
        return
    r = results[n]
    save(LOCATION, {"name": r["name"], "short": r["short"], "lat": r["lat"], "lon": r["lon"],
                    "key": f"{r['lat']:.4f},{r['lon']:.4f}"})
    eww_update(weather_search="false", weather_results=[], weather=menu_json())
    refresh(force=True)


def main(argv):
    cmd, args = (argv[1] if len(argv) > 1 else ""), argv[2:]
    if cmd == "json":
        print(json.dumps(menu_json(), ensure_ascii=False))
    elif cmd == "refresh":
        refresh(force=args[:1] == ["force"])
    elif cmd == "search":
        search(sys.stdin.read())
    elif cmd == "set" and args and args[0].lstrip("-").isdigit():
        set_place(int(args[0]))
    else:
        print(__doc__.split("\n\n", 2)[2].rstrip(), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
