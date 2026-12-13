"""Week-start resolution shared by get_stats.py and focus_daemon.py.

Day numbering matches modules/calendar/CalendarPopup.qml: 0=Sunday .. 6=Saturday.
Stdlib only, and nothing runs at import time - the daemon imports this at startup.
"""
import json
import os
from datetime import timedelta

_DAY_ABBR = ("Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat")


def week_start_day():
    """calendar.weekStart from the shell settings. Monday for "locale", unset or unreadable."""
    try:
        cfg = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"),
                           "quickshell", "settings.json")
        with open(cfg, encoding="utf-8") as fh:
            v = json.load(fh).get("calendar", {}).get("weekStart", "monday")
        if isinstance(v, bool):
            return 1
        if isinstance(v, (int, float)):
            return int(v) % 7
        t = str(v).strip().lower()
        if t == "sunday":
            return 0
        if t == "monday":
            return 1
    except Exception:
        pass
    return 1


def day_index(d, ws):
    """Position of date `d` within a week that starts on `ws`."""
    return ((d.weekday() + 1) % 7 - ws) % 7


def week_bounds(target, ws):
    start = target - timedelta(days=day_index(target, ws))
    return start, start + timedelta(days=6)


def week_range_str(start, end):
    return f"{start.strftime('%b')} {start.day} - {end.strftime('%b')} {end.day}"


def day_labels(ws):
    return [_DAY_ABBR[(ws + i) % 7] for i in range(7)]


def month_leading_blanks(first_day, ws):
    return day_index(first_day, ws)
