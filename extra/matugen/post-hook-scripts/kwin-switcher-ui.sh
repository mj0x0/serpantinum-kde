#!/usr/bin/env bash
# matugen templates see colours only, so ui.radius/ui.font/ui.opacity are appended here:
# the switcher follows the shell's corner and font knobs as well as the wallpaper.
set -euo pipefail

out="$HOME/.local/state/quickshell/generated/kwin-switcher.conf"
[[ -f "$out" ]] || exit 0

python3 -I - "$out" <<'PY'
import json, os, sys

dest = sys.argv[1]
ui = {}
try:
    with open(os.path.expanduser("~/.config/quickshell/settings.json"), encoding="utf-8") as fh:
        ui = json.load(fh).get("ui", {}) or {}
except (OSError, ValueError, AttributeError):
    ui = {}

def num(key, lo, hi):
    try:
        v = float(ui[key])
    except (KeyError, TypeError, ValueError):
        return None
    return int(round(max(lo, min(hi, v))))

font = ui.get("font") or "JetBrains Mono"
font = str(font).replace("\n", " ").strip() or "JetBrains Mono"

with open(dest, encoding="utf-8") as fh:
    lines = fh.read().splitlines()

# matugen rewrites the file every run, but keep this idempotent anyway.
kept, skipping = [], False
for line in lines:
    if line.strip().startswith("["):
        skipping = line.strip() == "[Ui]"
    if not skipping:
        kept.append(line)

kept += ["", "[Ui]"]
radius = num("radius", 0, 64)
if radius is not None:
    kept.append("radius=%d" % radius)
opacity = num("opacity", 20, 100)
kept.append("opacity=%d" % (100 if opacity is None else opacity))
kept.append("font=%s" % font)

tmp = dest + ".tmp"
with open(tmp, "w", encoding="utf-8") as fh:
    fh.write("\n".join(kept) + "\n")
os.replace(tmp, dest)
PY
