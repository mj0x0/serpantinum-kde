#!/usr/bin/env bash
# Ticking Spotify in Appearance is the whole setup: matugen renders color.ini, and this puts
# the theme those colours belong to in place and selects it. A user.css already there is
# theirs — colours still land, because matugen owns color.ini, not this file.
set -euo pipefail

command -v spicetify >/dev/null 2>&1 || exit 0
here="$(dirname -- "$(dirname -- "$(realpath -- "$0")")")"
src="$here/spicetify/user.css"
dest="${XDG_CONFIG_HOME:-$HOME/.config}/spicetify/Themes/Text"
[ -r "$src" ] || exit 0

mkdir -p "$dest"
[ -f "$dest/user.css" ] || cp -- "$src" "$dest/user.css"
spicetify config current_theme Text color_scheme "" inject_css 1 replace_colors 1 >/dev/null 2>&1 || exit 0
spicetify apply >/dev/null 2>&1 || true
