"""Excluded app classes, shared by get_stats.py and focus_daemon.py.

Exclusion filters at query time, never at record time, so un-excluding an app
restores its history. Stdlib only, and nothing runs at import time - the daemon
imports this at startup.
"""
import json
import os

# Lock-screen time is wall-clock, not focus, so it is never reported and the
# user cannot un-exclude it.
ALWAYS = ("Locked",)


def excluded_classes():
    """ALWAYS plus focustime.excludedApps from the shell settings."""
    out = list(ALWAYS)
    try:
        cfg = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"),
                           "quickshell", "settings.json")
        with open(cfg, encoding="utf-8") as fh:
            v = json.load(fh).get("focustime", {}).get("excludedApps", [])
        for cls in (v if isinstance(v, list) else ()):
            if isinstance(cls, str) and cls and cls not in out:
                out.append(cls)
    except Exception:
        pass
    return tuple(out)


def clause(excluded):
    """`AND app_class NOT IN (...)` and its params, for a query that has a WHERE."""
    if not excluded:
        return "", ()
    return " AND app_class NOT IN (%s)" % ",".join("?" * len(excluded)), tuple(excluded)
