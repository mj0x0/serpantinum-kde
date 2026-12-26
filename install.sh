#!/usr/bin/env bash
# serpantinum-KDE installer. The only script here: bootstrap, the whole install,
# and the two in-tree binaries it has to compile.
set -euo pipefail

# ── bootstrap ────────────────────────────────────────────────────────────────
# BASH_SOURCE is empty under `bash -c "$(curl ...)"`, and set -u makes an unguarded read fatal
# before anything runs, so this is the first thing in the file and it defaults.
SELF="${BASH_SOURCE[0]:-$0}"
# $0 is "bash" under the one-liner: a bare name that is not a file here is not a script path,
# and without this the dirname below would make RICE the working directory.
case "$SELF" in */*) ;; *) [ -f "$SELF" ] || SELF="" ;; esac
RICE=""
if [ -n "$SELF" ]; then
    RICE="$(cd -P -- "$(dirname -- "$SELF")" 2>/dev/null && pwd -P)" || RICE=""
fi

SHELL_NAME="serpantinum-kde"
# Quickshell finds a config as <xdg config>/quickshell/<name>/shell.qml, so the installed
# shell is `qs -c serpantinum-kde` from anywhere. The checkout is only the source.
SHELL_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/$SHELL_NAME"
APPS="$HOME/.local/share/applications"
KGA="${XDG_DATA_HOME:-$HOME/.local/share}/kglobalaccel"
AUTOSTART="$HOME/.config/autostart"
HOME_SRC="$HOME/.local/share/serpantinum-kde"
SRC_DIR="$HOME_SRC/src"
# Only a clone this script made carries this, and only such a clone goes in the manifest:
# the updater checks out branches in whatever srcDir names, so it must never be the user's own repo.
SRC_MARKER=".serpantinum-managed"
BACKUP_ROOT="$HOME_SRC/backups"
# Quickshell's Caching hardcodes $HOME/.local/state/quickshell, so the manifest does too.
MANIFEST="$HOME/.local/state/quickshell/update/manifest.json"
STAMP="$(date +%Y%m%d-%H%M%S)"
ASSUME_YES=0
ARGS=()

REPO_SLUG="$(printf '%s' "${REPO_SLUG:-mj0x0/quickshell-rice-mj0x0}" | tr -cd 'A-Za-z0-9._/-')"
BRANCH="$(printf '%s' "${SERPANTINUM_KDE_BRANCH:-main}" | tr -cd 'A-Za-z0-9._/-')"
case "$REPO_SLUG" in */*/*|/*|*/) REPO_SLUG=mj0x0/quickshell-rice-mj0x0 ;; */*) ;; *) REPO_SLUG=mj0x0/quickshell-rice-mj0x0 ;; esac
[ -n "$BRANCH" ] || BRANCH=main

if [ -t 1 ]; then
    B=$'\033[1m'; DIM=$'\033[2m'; GRN=$'\033[32m'; YLW=$'\033[33m'; RED=$'\033[31m'; O=$'\033[0m'
else
    B=""; DIM=""; GRN=""; YLW=""; RED=""; O=""
fi
say()  { printf '%s\n' "$*"; }
head1() { printf '\n%s%s%s\n' "$B" "$*" "$O"; }
ok()   { printf '  %s✓%s %s\n' "$GRN" "$O" "$*"; }
skip() { printf '  %s·%s %s\n' "$DIM" "$O" "$*"; }
warn() { printf '  %s!%s %s\n' "$YLW" "$O" "$*"; }
die()  { printf '%serror:%s %s\n' "$RED" "$O" "$*" >&2; exit 1; }
tilde() { case "$1" in "$HOME"/*) printf '~/%s\n' "${1#"$HOME"/}" ;; *) printf '%s\n' "$1" ;; esac; }

# Each of these is said once where it happens, then again at the end: by then the run has
# scrolled far past it, and a user who misses them thinks the install half-failed.
NEEDS_LOGOUT=()
NEEDS_RESTART=()
note_logout()  { NEEDS_LOGOUT+=("$1"); }
note_restart() { NEEDS_RESTART+=("$1"); }

print_followup() {
    if [ "${#NEEDS_RESTART[@]}" -gt 0 ]; then
        head1 "The shell has to be started fresh"
        say "  These only take effect in a shell started after this run:"
        printf '      %s\n' "${NEEDS_RESTART[@]}"
        say "  $DIM""Already running one?  qs -c $SHELL_NAME kill; qs -n -d -c $SHELL_NAME""$O"
    fi
    if [ "${#NEEDS_LOGOUT[@]}" -gt 0 ]; then
        head1 "Log out and back in"
        say "  These are installed and on disk. Nothing is wrong — this session simply cannot"
        say "  pick them up, because each is read once when the session starts:"
        printf '      %s\n' "${NEEDS_LOGOUT[@]}"
    fi
}

# The documented entry point is `bash -c "$(curl ...)"`, which keeps stdin on the terminal.
# Anything else gets /dev/tty, and with neither there is no consent to take.
CAN_PROMPT=1
PROMPT_SRC=""
if [ -t 0 ]; then
    :
elif ( exec </dev/tty ) 2>/dev/null; then   # readable is not openable: a detached run has no tty
    PROMPT_SRC=/dev/tty
else
    CAN_PROMPT=0
fi

prompt_line() {   # prompt_line <prompt> — the reply, empty when there is nothing to ask on
    local reply=""
    if [ "$CAN_PROMPT" = 1 ]; then
        if [ -n "$PROMPT_SRC" ]; then
            read -r -p "$1" reply <"$PROMPT_SRC" || reply=""
        else
            read -r -p "$1" reply || reply=""
        fi
    fi
    printf '%s' "$reply"
}

ask() {   # ask <prompt> <default y|n>
    # -y takes the DEFAULT, not yes: migrate's deletions default to n and stay that way.
    [ "$ASSUME_YES" = 1 ] && { [ "$2" = y ]; return; }
    local reply def="$2"
    if [ "$CAN_PROMPT" != 1 ]; then
        skip "no terminal to ask on, so \"$1\" is a no — pass -y to take every default"
        return 1
    fi
    reply="$(prompt_line "  $1 [$( [ "$def" = y ] && echo 'Y/n' || echo 'y/N' )] ")"
    reply="${reply:-$def}"
    [ "${reply,,}" = y ]
}

# Under `curl ... | bash` this script IS stdin, so a child that reads stdin eats the rest of
# the file. Every privileged or interactive child runs through this: the terminal, or nothing.
run_tty() {   # run_tty <cmd> [arg...]
    if [ -t 0 ]; then
        "$@"
    elif [ -n "$PROMPT_SRC" ]; then
        "$@" <"$PROMPT_SRC"
    else
        "$@" </dev/null
    fi
}

in_checkout() {
    [ -n "$RICE" ] || return 1
    [ -f "$RICE/shell.qml" ] && [ -d "$RICE/modules" ] && [ -d "$RICE/services" ]
}

# `pacman -Si` reads the sync databases, and a never-synced one makes every -S die with
# "target not found". Every pacman install here goes through this first.
pacman_db_ok() {
    pacman -Si pacman >/dev/null 2>&1 && return 0
    warn "the pacman sync databases are unusable; nothing can be installed from them"
    say "      sudo pacman -Sy"
    ask "Refresh them?" y && { run_tty sudo pacman -Sy || warn "pacman -Sy did not finish cleanly"; }
    pacman -Si pacman >/dev/null 2>&1
}

ensure_git() {
    command -v git >/dev/null 2>&1 && return 0
    command -v pacman >/dev/null 2>&1 \
        || die "git is missing and this is not an Arch system. Install git with your own package manager and run this again — the port is Arch-first and does not carry a distro matrix."
    warn "git is missing, and the clone needs it"
    say "      sudo pacman -S --needed git"
    ask "Run that?" y || die "no git, no clone — install git and run this again"
    pacman_db_ok || die "the pacman sync databases still cannot answer — run sudo pacman -Sy yourself, then this again"
    run_tty sudo pacman -S --needed git || die "pacman could not install git"
    command -v git >/dev/null 2>&1 || die "git is still missing"
}

# Never --force and never reset --hard: a dirty clone is the user's work, not ours to throw away.
refresh_src() {
    local dirty
    dirty="$(git -C "$SRC_DIR" status --porcelain 2>/dev/null)" \
        || die "$(tilde "$SRC_DIR") is not a usable git clone — move it aside and run this again"
    [ -z "$dirty" ] || die "$(tilde "$SRC_DIR") has local changes, and nothing here will force over them:
$dirty
  Commit them, drop them, or move that directory aside, then run this again."
    git -C "$SRC_DIR" fetch --filter=blob:none origin "$BRANCH" \
        || die "could not fetch $BRANCH from https://github.com/$REPO_SLUG.git"
    # An apply leaves the clone detached, so this is the one command left that could
    # orphan a commit — and --quiet would swallow git's own warning about it.
    local head
    head="$(git -C "$SRC_DIR" rev-parse --verify --quiet HEAD 2>/dev/null || true)"
    if [ -n "$head" ] && ! git -C "$SRC_DIR" merge-base --is-ancestor \
            "$head" "origin/$BRANCH" 2>/dev/null; then
        die "$(tilde "$SRC_DIR") is sitting on ${head:0:7}, which origin/$BRANCH does not
  contain. Checking out $BRANCH would leave those commits reachable from nothing, so
  nothing was touched — sort it out in that clone first."
    fi
    git -C "$SRC_DIR" checkout --quiet "$BRANCH" \
        || die "could not check out $BRANCH in $(tilde "$SRC_DIR")"
    git -C "$SRC_DIR" merge --ff-only "origin/$BRANCH" >/dev/null \
        || die "$(tilde "$SRC_DIR") has diverged from origin/$BRANCH — sort that out there first"
}

# The clone the updater is allowed to operate on, and the only one the manifest may name.
write_src_marker() {
    printf 'slug=%s\nbranch=%s\n' "$REPO_SLUG" "$BRANCH" > "$SRC_DIR/$SRC_MARKER"
    # Excluded locally, or refresh_src's porcelain check would read it as the user's own change.
    mkdir -p "$SRC_DIR/.git/info" 2>/dev/null || true
    if ! grep -qxF "/$SRC_MARKER" "$SRC_DIR/.git/info/exclude" 2>/dev/null; then
        printf '/%s\n' "$SRC_MARKER" >> "$SRC_DIR/.git/info/exclude" \
            || warn "could not exclude $SRC_MARKER there — the next run will read it as a local change"
    fi
}

managed_src() {   # managed_src <dir>
    [ -f "$1/$SRC_MARKER" ]
}

bootstrap_src() {   # no checkout beside this script: clone one and run its install.sh
    # One bootstrap per run: without this a clone that carries install.sh but not the rest
    # re-execs into the same test forever, fetching every time.
    [ -z "${SERPANTINUM_KDE_BOOTSTRAP:-}" ] \
        || die "$(tilde "$SRC_DIR") was cloned and re-run already, and it still has no shell.qml, modules/ and services/ at its root — that clone is not serpantinum-KDE. Check REPO_SLUG and SERPANTINUM_KDE_BRANCH, or move that directory aside and run this again."
    head1 "Bootstrap"
    ensure_git
    mkdir -p "$HOME_SRC"
    if [ -d "$SRC_DIR/.git" ]; then
        refresh_src
        ok "refreshed $(tilde "$SRC_DIR") ($BRANCH)"
    elif [ -e "$SRC_DIR" ]; then
        die "$(tilde "$SRC_DIR") exists and is not a git clone — move it aside and run this again"
    else
        say "  cloning $REPO_SLUG ($BRANCH)"
        git clone --filter=blob:none --branch "$BRANCH" \
            "https://github.com/$REPO_SLUG.git" "$SRC_DIR" \
            || die "could not clone https://github.com/$REPO_SLUG.git"
        ok "source -> $(tilde "$SRC_DIR")"
    fi
    [ -f "$SRC_DIR/install.sh" ] \
        || die "$(tilde "$SRC_DIR")/install.sh is missing — that clone is not serpantinum-KDE"
    write_src_marker
    export SERPANTINUM_KDE_BOOTSTRAP=1
    exec bash "$SRC_DIR/install.sh" "$@"
}

usage() {
    cat <<'EOF'
serpantinum-KDE installer

  ./install.sh                  everything: deps, shell, wallpaper, switcher, matugen,
                                lock screen, Spicetify and the Obsidian dashboard
  ./install.sh check            list what is missing, change nothing
  ./install.sh deps             install what is missing (pacman, plus an AUR helper)
  ./install.sh core             deps, build and install the shell, no extras
  ./install.sh wallpaper        reinstall the Plasma wallpaper plugin (core installs it)
  ./install.sh matugen          reinstall the templates and the Plasma hook (core installs them)
  ./install.sh tabbox           reinstall the KWin task switcher (core installs it)
  ./install.sh shortcuts        reinstall the KDE shortcut actions (core installs them)
  ./install.sh update           replace the installed shell and everything derived from it
  ./install.sh migrate          adopt an older or hand-made install, after reporting what it found
  ./install.sh dev              sync this checkout into the install on every save, and reload
  ./install.sh <one> [arg]      redo one piece: lockscreen | spicetify | obsidian [vault]
  -y                            take the default answer to every question
  -h, --help                    this text, before anything is cloned

With no checkout beside it this clones one into ~/.local/share/serpantinum-kde/src and
re-runs itself from there. On a fresh machine:

  bash -c "$(curl -fsSL https://raw.githubusercontent.com/mj0x0/quickshell-rice-mj0x0/main/install.sh)"
  fish: bash -c (curl -fsSL https://raw.githubusercontent.com/mj0x0/quickshell-rice-mj0x0/main/install.sh | string collect)

That form keeps stdin on the terminal. Under `curl ... | bash` stdin is the script itself, so
pacman, makepkg and the AUR helper are handed /dev/tty instead — and /dev/null when there is no
terminal at all, where every question here is answered "no" unless you pass -y. REPO_SLUG and
SERPANTINUM_KDE_BRANCH override where the clone comes from.
EOF
}

parse_flags() {   # before the bootstrap: -y has to cover its prompts, --help must clone nothing
    ARGS=()
    local a
    for a in "$@"; do
        case "$a" in
            -y|--yes)  ASSUME_YES=1 ;;
            -h|--help) usage; exit 0 ;;
            *)         ARGS+=("$a") ;;
        esac
    done
}

parse_flags "$@"
in_checkout || bootstrap_src "$@"

# ── safety ───────────────────────────────────────────────────────────────────
RICE_P="$RICE"
SHELL_DIR_P="$SHELL_DIR"
GUARDED=0
SHELL_LINK_OK=0   # set when the user has already agreed to replace a symlinked $SHELL_DIR

resolve_paths() {
    RICE_P="$(cd -P -- "$RICE" 2>/dev/null && pwd -P)" || RICE_P="$RICE"
    if [ -d "$SHELL_DIR" ]; then
        SHELL_DIR_P="$(cd -P -- "$SHELL_DIR" 2>/dev/null && pwd -P)" || SHELL_DIR_P="$SHELL_DIR"
    else
        SHELL_DIR_P="$SHELL_DIR"
    fi
}

# Runs once, before anything touches a path under $SHELL_DIR.
guard_shell_dir() {
    [ "$GUARDED" = 1 ] && return 0
    GUARDED=1
    resolve_paths
    if [ -L "$SHELL_DIR" ]; then
        local target
        target="$(cd -P -- "$SHELL_DIR" 2>/dev/null && pwd -P)" \
            || target="$(readlink -f -- "$SHELL_DIR" 2>/dev/null || true)"
        # Tested while the link is still there: once it is gone the equality below cannot see it.
        if [ -n "$target" ]; then
            case "$RICE_P" in
                "$target"|"$target"/*)
                    die "this checkout and the installed shell are the same directory:
  $target
  $(tilde "$SHELL_DIR") is a symlink to it, so installing would move the source out from under
  itself. Run the installer from a separate clone (the bootstrap keeps one at
  $(tilde "$SRC_DIR")), or move that link aside first." ;;
            esac
        fi
        if [ "$SHELL_LINK_OK" != 1 ]; then
            warn "$(tilde "$SHELL_DIR") is a symlink to ${target:-nowhere}, not an installed copy"
            ask "Replace it with a real installed copy?" n \
                || die "left the symlink alone, and nothing else was changed — move it aside yourself, then run this again"
        fi
        # Moves the LINK, never the tree it points at, so the checkout behind it is untouched.
        backup_managed "$SHELL_DIR"
        resolve_paths
    fi
    if [ "$RICE_P" = "$SHELL_DIR_P" ]; then
        die "this checkout and the installed shell are the same directory:
  $SHELL_DIR_P
  Installing would move the source out from under itself. Run the installer from a separate
  clone (the bootstrap keeps one at $(tilde "$SRC_DIR")), or move that copy aside first."
    fi
    return 0
}

# For what this installer itself wrote, and nothing else: out of ~/.config/quickshell entirely,
# because Quickshell reads every named subdirectory there as another config. prune_backups
# keeps the newest few, so a file of the user's must never go in here.
backup_managed() {   # move one of our own trees into this run's backup directory
    [ -e "$1" ] || [ -L "$1" ] || return 0
    local dest="$BACKUP_ROOT/$STAMP" name
    name="$(basename -- "$1")"
    mkdir -p "$dest"
    [ -e "$dest/$name" ] && name="$name.$$"
    mv -- "$1" "$dest/$name"
    skip "kept your old $(basename -- "$1") in $(tilde "$dest")"
    prune_backups
}

# The user's own file: it stays in its own directory, under its own name, and is never pruned.
backup_user() {   # move a file of theirs aside, beside itself
    [ -e "$1" ] || return 0
    mv -- "$1" "$1.bak.$STAMP"
    skip "kept your old $(basename -- "$1") as $(tilde "$1.bak.$STAMP")"
}

prune_backups() {
    [ -d "$BACKUP_ROOT" ] || return 0
    local old
    while IFS= read -r old; do
        [ -n "$old" ] || continue
        rm -rf -- "$BACKUP_ROOT/$old"
    done < <(ls -1 -- "$BACKUP_ROOT" 2>/dev/null | sort -r | tail -n +4)
    return 0
}

# ── manifest ─────────────────────────────────────────────────────────────────
# install.sh is the only writer of manifest.json. helpers/update.py and the Updater read it.
MANIFEST_FILES=()
EXTRAS_DONE=()

record() {   # record <kind> <path>...
    local kind="$1"; shift
    local p
    for p in "$@"; do
        MANIFEST_FILES+=("$kind"$'\t'"$p")
    done
    return 0
}

record_tree() {   # record_tree <kind> <dir>
    local kind="$1" dir="$2" f
    [ -d "$dir" ] || return 0
    while IFS= read -r -d '' f; do
        MANIFEST_FILES+=("$kind"$'\t'"$f")
    done < <(find "$dir" \( -type f -o -type l \) -print0 2>/dev/null)
    return 0
}

record_matugen() {   # only the files we shipped, never the user's own templates beside them
    local dest="$1" rel
    while IFS= read -r -d '' rel; do
        MANIFEST_FILES+=("matugen"$'\t'"$dest/${rel#./}")
    done < <(cd -P -- "$RICE/extra/matugen" 2>/dev/null && find . -type f -not -path '*/__pycache__/*' -print0)
    return 0
}

# The updater checks commits out in srcDir, so it may only ever name a clone this script
# made. Installing from someone's own checkout therefore gets a clone of its own, rather
# than leaving self-update switched off for everyone who did not use the one-liner.
# Never fatal: the install has already succeeded by the time this runs.
MANAGED_SRC=""
ensure_managed_src() {
    MANAGED_SRC=""
    if managed_src "$RICE_P"; then MANAGED_SRC="$RICE_P"; return 0; fi
    if ! command -v git >/dev/null 2>&1; then
        skip "no git, so no update source — Settings -> Update stays off"
        return 0
    fi
    head1 "Update source"
    if [ -d "$SRC_DIR/.git" ]; then
        if [ -n "$(git -C "$SRC_DIR" status --porcelain 2>/dev/null)" ]; then
            warn "$(tilde "$SRC_DIR") has local changes — left alone, Settings -> Update stays off"
            return 0
        fi
        git -C "$SRC_DIR" remote set-url origin "https://github.com/$REPO_SLUG.git" 2>/dev/null || true
        git -C "$SRC_DIR" fetch --filter=blob:none --quiet origin "$BRANCH" 2>/dev/null \
            || warn "could not reach origin — Settings -> Update will try again itself"
    elif [ -e "$SRC_DIR" ]; then
        warn "$(tilde "$SRC_DIR") exists and is not a clone — Settings -> Update stays off"
        return 0
    else
        mkdir -p "$HOME_SRC"
        say "  fetching it from $REPO_SLUG ($BRANCH) — about 25 MB, so Settings -> Update works"
        if ! git clone --filter=blob:none --branch "$BRANCH" --quiet \
                "https://github.com/$REPO_SLUG.git" "$SRC_DIR" 2>/dev/null; then
            rm -rf -- "$SRC_DIR"
            warn "could not clone it — Settings -> Update stays off until the next install"
            return 0
        fi
    fi
    write_src_marker
    MANAGED_SRC="$SRC_DIR"
    ok "update source -> $(tilde "$SRC_DIR")"
    return 0
}

write_manifest() {
    local commit src extras=""
    commit="$(git -C "$RICE" rev-parse HEAD 2>/dev/null || true)"
    case "$commit" in *[!0-9a-f]*|"") commit="" ;; esac
    ensure_managed_src
    src="$MANAGED_SRC"
    [ ${#EXTRAS_DONE[@]} -eq 0 ] || extras="${EXTRAS_DONE[*]}"

    # Through a file, never a pipe: `python3 -` reads its program from stdin, so the
    # heredoc below replaces any pipe and the records never arrive. NUL-separated,
    # because a command substitution would drop the NULs.
    local list
    list="$(mktemp "${TMPDIR:-/tmp}/serpantinum-manifest.XXXXXX")"
    [ ${#MANIFEST_FILES[@]} -eq 0 ] || printf '%s\0' "${MANIFEST_FILES[@]}" > "$list"
    python3 - "$MANIFEST" "$commit" "$BRANCH" "$REPO_SLUG" \
        "$SHELL_DIR" "$src" "${AUR_HELPER:-}" "$extras" "$list" <<'PY'
import json, os, sys
from datetime import datetime, timezone

path, commit, branch, slug, shell_dir, src_dir, helper, extras, listfile = sys.argv[1:10]

entries = {}
with open(listfile, "rb") as fh:
    for rec in fh.read().decode("utf-8", "replace").split("\0"):
        if not rec:
            continue
        kind, _, p = rec.partition("\t")
        if p:
            entries[p] = kind

old_extras = []
try:
    with open(path, encoding="utf-8") as fh:
        prev = json.load(fh)
except (OSError, ValueError):
    prev = None
if isinstance(prev, dict):
    old_extras = [e for e in (prev.get("extras") or []) if isinstance(e, str)]
    # A path this run did not write stays on the list while it is still on disk, so a later
    # update can still delete what a new commit drops.
    for f in prev.get("files") or []:
        if not isinstance(f, dict):
            continue
        p = f.get("path")
        if isinstance(p, str) and p not in entries and os.path.lexists(p):
            entries[p] = str(f.get("kind") or "shell")

doc = {
    "schema": 1,
    "commit": commit,
    "branch": branch,
    "slug": slug,
    "installedAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "shellDir": shell_dir,
    "srcDir": src_dir,
    "aurHelper": helper,
    "extras": list(dict.fromkeys(old_extras + extras.split())),
    "files": [{"path": p, "kind": entries[p]} for p in sorted(entries)],
}
os.makedirs(os.path.dirname(path), exist_ok=True)
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as fh:
    json.dump(doc, fh, indent=1)
    fh.write("\n")
os.replace(tmp, path)
PY
    rm -f -- "$list"
    ok "manifest -> $(tilde "$MANIFEST") (${#MANIFEST_FILES[@]} paths recorded)"
}

# ── dependencies ─────────────────────────────────────────────────────────────
# bin:package:what breaks without it. This is the list; nothing else duplicates it.
REQUIRED=(
    "qs:quickshell:the shell itself"   # version checked separately, see quickshell_ok
    "python3:python:every helper backend"
    "git:git:the bootstrap clone, the update source tree and every commit the Updater lists"
    # curl is required, not optional: the one-liner that installs this IS a curl call.
    "curl:curl:the install one-liner, weather and album art"
    "kreadconfig6:kconfig:KDE config reads and writes"
    "kpackagetool6:kpackage:installing the Plasma wallpaper plugin"
    "spectacle:spectacle:screenshot captures and the freeze when kwinshot is not built"
    "magick:imagemagick:cropping screenshots, wallpaper thumbnails and Wallhaven"
    "timeout:coreutils:helper timeouts"
    "setpriv:util-linux:reaping helper children"
    "inotifywait:inotify-tools:live settings reload"
    "ip:iproute2:network panel addresses"
    "gdbus:glib2:KDE Connect and power monitors"
    "qdbus6:qt6-tools:the KDE Connect bridge"
    "jq:jq:screencast detection, equaliser"
    "pw-dump:pipewire:audio device state"
    "wpctl:wireplumber:default sink lookup"
    "pactl:libpulse:audio routing"
    "notify-send:libnotify:helper notifications"
    "xdg-open:xdg-utils:opening files from the shell"
)
OPTIONAL=(
    "playerctl:playerctl:media controls"
    "cava:cava:the music visualiser"
    "easyeffects:easyeffects:the equaliser"
    "songrec:songrec:song recognition"
    "qalc:libqalculate:the launcher calculator"
    "cliphist:cliphist:the clipboard panel"
    "wl-paste:wl-clipboard:the clipboard panel, copying a screenshot"
    "wl-clip-persist:wl-clip-persist:clipboard surviving the app that copied"
    "fd:fd:the launcher's file search"
    "dbus-monitor:dbus:waiting on MPRIS instead of polling"
    "swappy:swappy:annotating a screenshot before saving"
    "zbarimg:zbar:the QR scanner in the screenshot overlay"
    # One tesseract-data-<lang> per language; eng is the minimum, heb for Hebrew.
    "tesseract:tesseract-data-eng:text recognition in the screenshot overlay"
    "xdg-user-dir:xdg-user-dirs:the Screenshots folder, ~/Pictures otherwise"
    "ffmpeg:ffmpeg:video wallpaper frames, recording thumbnails"
    "gpu-screen-recorder:gpu-screen-recorder:screen recording from the screenshot overlay"
    "mkvpropedit:mkvtoolnix-cli:HDR peak metadata on recordings, or players crush them"
    "bluetoothctl:bluez-utils:the Bluetooth panel"
    "nmcli:networkmanager:VPN status"
    "kscreen-doctor:libkscreen:the monitor list in the wallpaper picker"
    "matugen:matugen:all theming"
)

MISSING_REQ=()   # package names, for install_deps
MISSING_OPT=()

QS_MIN=0.3.1

# True only for real Quickshell at QS_MIN or newer.
quickshell_ok() {
    local line ver
    line="$(qs --version 2>/dev/null | head -1)"
    case "$line" in
        "Quickshell "*) ;;
        "") warn "\`qs --version\` printed nothing"; return 1 ;;
        *)  warn "\`qs\` here is ${line%% *}, not Quickshell — it installs the same binary names"
            return 1 ;;
    esac
    ver="${line#Quickshell }"; ver="${ver%% *}"
    if [ "$(printf '%s\n%s\n' "$QS_MIN" "$ver" | sort -V | head -1)" != "$QS_MIN" ]; then
        warn "Quickshell $ver is older than $QS_MIN"
        return 1
    fi
    return 0
}

EXTRA_REQ=()
EXTRA_REQ_WHY=()

# The required items no PATH lookup can see. A function because the recheck after installing
# has to probe them exactly the way the first pass found them.
check_extra_req() {
    EXTRA_REQ=(); EXTRA_REQ_WHY=()
    # `qs` on PATH proves nothing: noctalia-qs ships /usr/bin/qs AND /usr/bin/quickshell,
    # so a binary check passes on a fork whose Networking and Polkit modules we cannot use.
    if command -v qs >/dev/null 2>&1 && ! quickshell_ok; then
        EXTRA_REQ+=(quickshell); EXTRA_REQ_WHY+=("quickshell $QS_MIN or newer — Networking and Polkit need it")
    fi
    python3 -c 'import gi' 2>/dev/null   || { EXTRA_REQ+=(python-gobject); EXTRA_REQ_WHY+=("python-gobject — keep awake, hidden SSIDs"); }
    python3 -c 'import dbus' 2>/dev/null || { EXTRA_REQ+=(python-dbus);    EXTRA_REQ_WHY+=("python-dbus — the power watcher"); }
    local qmldir families
    qmldir="$(qmake6 -query QT_INSTALL_QML 2>/dev/null || echo /usr/lib/qt6/qml)"
    [ -d "$qmldir/QtMultimedia" ] || { EXTRA_REQ+=(qt6-multimedia); EXTRA_REQ_WHY+=("qt6-multimedia — the wallpaper plugin imports it; without it the desktop draws nothing"); }
    families="$(fc-list : family 2>/dev/null || true)"
    case "$families" in
        *"Iosevka Nerd Font"*) : ;;
        *) EXTRA_REQ+=(ttf-iosevka-nerd); EXTRA_REQ_WHY+=("ttf-iosevka-nerd — EVERY icon in the shell") ;;
    esac
    return 0
}

check_deps() {   # check_deps [--offer] — --offer installs what is missing
    local offer=0
    [ "${1:-}" = --offer ] && offer=1
    head1 "Dependencies"
    MISSING_REQ=(); MISSING_OPT=()
    local why_req=() why_opt=() entry bin pkg why
    for entry in "${REQUIRED[@]}"; do
        IFS=: read -r bin pkg why <<< "$entry"
        command -v "$bin" >/dev/null 2>&1 && continue
        MISSING_REQ+=("$pkg"); why_req+=("$pkg ($bin) — $why")
    done
    for entry in "${OPTIONAL[@]}"; do
        IFS=: read -r bin pkg why <<< "$entry"
        command -v "$bin" >/dev/null 2>&1 && continue
        MISSING_OPT+=("$pkg"); why_opt+=("$pkg ($bin) — $why")
    done

    check_extra_req
    if [ ${#EXTRA_REQ[@]} -gt 0 ]; then
        MISSING_REQ+=("${EXTRA_REQ[@]}"); why_req+=("${EXTRA_REQ_WHY[@]}")
    fi
    python3 -c 'import PIL' 2>/dev/null  || { MISSING_OPT+=(python-pillow);  why_opt+=("python-pillow — Focus Time game icons"); }

    if [ ${#MISSING_REQ[@]} -eq 0 ]; then
        ok "everything required is present"
    else
        warn "missing, and the shell needs these:"
        printf '      %s\n' "${why_req[@]}"
    fi
    if [ ${#MISSING_OPT[@]} -gt 0 ]; then
        skip "missing, each costs one feature and nothing else:"
        printf '      %s\n' "${why_opt[@]}"
        command -v tesseract >/dev/null 2>&1 \
            || skip "tesseract needs one tesseract-data-<lang> pack per language (eng is the minimum, heb for Hebrew)"
    fi
    [ "$offer" = 1 ] || return 0

    [ ${#MISSING_REQ[@]} -eq 0 ] || { install_pkgs "required" "${MISSING_REQ[@]}"; }
    [ ${#MISSING_OPT[@]} -eq 0 ] || { ask "Install the optional ones too?" y && install_pkgs "optional" "${MISSING_OPT[@]}"; }

    # Re-check: nothing below works without the required set, and that includes the five
    # items a PATH lookup cannot see — a missing font is every icon in the shell.
    local still=() entry2 bin2 pkg2
    for entry2 in "${REQUIRED[@]}"; do
        IFS=: read -r bin2 pkg2 _ <<< "$entry2"
        command -v "$bin2" >/dev/null 2>&1 || still+=("$pkg2")
    done
    check_extra_req
    [ ${#EXTRA_REQ[@]} -eq 0 ] || still+=("${EXTRA_REQ[@]}")
    [ ${#still[@]} -eq 0 ] || ask "Still missing: ${still[*]}. Carry on anyway?" n || exit 1
    return 0
}

# ── AUR helper ───────────────────────────────────────────────────────────────
# Every helper we know, by the binary it installs; the -bin packages ship the same names.
AUR_HELPERS=(paru yay pikaur trizen aurman aura rua pamac yaourt paru-bin yay-bin)
AUR_HELPER=""
AUR_PICKED=0
AUR_ARGV=()

aur_argv() {   # the install command for the chosen helper
    case "$AUR_HELPER" in
        aura)  AUR_ARGV=("$AUR_HELPER" -A --needed) ;;
        pamac) AUR_ARGV=("$AUR_HELPER" build) ;;
        rua)   AUR_ARGV=("$AUR_HELPER" install) ;;
        *)     AUR_ARGV=("$AUR_HELPER" -S --needed) ;;
    esac
}

bootstrap_paru() {
    [ "$(id -u)" = 0 ] && { warn "running as root — makepkg refuses to build as root; install an AUR helper as your own user"; return 1; }
    warn "no AUR helper is installed"
    ask "Build paru from the AUR now?" y || { skip "left alone — the AUR package names are printed instead"; return 1; }
    run_tty sudo pacman -S --needed base-devel git || { warn "pacman could not install base-devel and git"; return 1; }
    local tmp
    tmp="$(mktemp -d "${TMPDIR:-/tmp}/serpantinum-paru.XXXXXX")"
    if ! git clone --depth 1 https://aur.archlinux.org/paru.git "$tmp/paru" >/dev/null 2>&1; then
        rm -rf -- "$tmp"; warn "could not clone paru from the AUR"; return 1
    fi
    if ! ( cd "$tmp/paru" || exit 1; run_tty makepkg -si ); then
        rm -rf -- "$tmp"; warn "makepkg did not finish — install an AUR helper yourself"; return 1
    fi
    rm -rf -- "$tmp"
    command -v paru >/dev/null 2>&1 || { warn "paru is still not on PATH"; return 1; }
    AUR_HELPER=paru
    ok "paru installed"
    return 0
}

pick_aur_helper() {   # chosen once per run; recorded in the manifest
    [ "$AUR_PICKED" = 1 ] && { [ -n "$AUR_HELPER" ]; return; }
    AUR_PICKED=1
    local found=() h i reply
    for h in "${AUR_HELPERS[@]}"; do
        command -v "$h" >/dev/null 2>&1 && found+=("$h")
    done
    if [ ${#found[@]} -eq 0 ]; then
        bootstrap_paru || return 1
    elif [ ${#found[@]} -eq 1 ]; then
        AUR_HELPER="${found[0]}"
        skip "AUR helper: $AUR_HELPER"
    else
        say "      more than one AUR helper is installed:"
        for i in "${!found[@]}"; do say "      $((i + 1))  ${found[$i]}"; done
        AUR_HELPER="${found[0]}"
        if [ "$ASSUME_YES" != 1 ] && [ "$CAN_PROMPT" = 1 ]; then
            reply="$(prompt_line "  Which one? [1-${#found[@]}, default 1] ")"
            case "$reply" in
                ''|*[!0-9]*) : ;;
                *) if [ "$reply" -ge 1 ] && [ "$reply" -le ${#found[@]} ]; then
                       AUR_HELPER="${found[$((reply - 1))]}"
                   fi ;;
            esac
        fi
        skip "AUR helper: $AUR_HELPER"
    fi
    [ -n "$AUR_HELPER" ]
}

install_pkgs() {   # install_pkgs <label> <pkg>...
    local label="$1"; shift
    local pkgs=("$@") repo=() aur=() p

    if ! command -v pacman >/dev/null 2>&1; then
        warn "not an Arch system — install the $label packages with your own package manager:"
        printf '      %s\n' "${pkgs[@]}"
        return 0
    fi

    # pacman -Si is also the only repo-vs-AUR classifier here, so an empty database — a freshly
    # installed machine, the one-liner's whole audience — would call every repo package AUR-only.
    if ! pacman_db_ok; then
        warn "still no usable sync database — install the $label packages yourself:"
        printf '      %s\n' "${pkgs[@]}"
        return 0
    fi

    for p in "${pkgs[@]}"; do
        if pacman -Si "$p" >/dev/null 2>&1; then repo+=("$p"); else aur+=("$p"); fi
    done
    if [ ${#repo[@]} -eq 0 ] && [ ${#aur[@]} -gt 1 ]; then
        warn "not one of the $label packages is in the sync databases — that is a stale database, not an AUR list:"
        printf '      %s\n' "${aur[@]}"
        say "      $DIM""Run sudo pacman -Syu, then this again.""$O"
        return 0
    fi

    if [ ${#repo[@]} -gt 0 ]; then
        say "      sudo pacman -S --needed ${repo[*]}"
        if ask "Run that?" y; then
            run_tty sudo pacman -S --needed "${repo[@]}" || warn "pacman did not finish cleanly"
        fi
    fi

    if [ ${#aur[@]} -gt 0 ]; then
        if pick_aur_helper; then
            aur_argv
            say "      ${AUR_ARGV[*]} ${aur[*]}"
            if ask "Run that? (AUR)" y; then
                run_tty "${AUR_ARGV[@]}" "${aur[@]}" || warn "$AUR_HELPER did not finish cleanly"
            fi
        else
            warn "AUR-only, and no helper to build them:"
            printf '      %s\n' "${aur[@]}"
        fi
    fi
    return 0
}

# ── the two in-tree binaries ─────────────────────────────────────────────────
build_binaries() {
    head1 "Building the helpers"
    guard_shell_dir   # it compiles into $SHELL_DIR/helpers, so the link has to be gone first
    resolve_paths
    [ -d "$SHELL_DIR/helpers" ] || { warn "nothing installed at $(tilde "$SHELL_DIR") yet — no helpers to build"; return 0; }
    local kh="$SHELL_DIR/helpers/kholidays"
    if command -v g++ >/dev/null 2>&1 && pkg-config --exists Qt6Core 2>/dev/null && [ -d /usr/include/KF6/KHolidays ]; then
        if ( cd "$kh" || exit 1
             # shellcheck disable=SC2046
             g++ -std=c++17 -O2 -fPIC khdump.cpp -o khdump \
                 $(pkg-config --cflags --libs Qt6Core) \
                 -I/usr/include/KF6 -I/usr/include/KF6/KHolidays -lKF6Holidays ); then
            ok "khdump"
            record binary "$kh/khdump"
        else
            warn "khdump did not build — the Calendar drops holidays"
        fi
    else
        warn "khdump skipped — needs gcc, qt6-base and kholidays; the Calendar drops holidays"
    fi

    # Never fatal: without it the screenshot overlay keeps freezing via Spectacle.
    local ks="$SHELL_DIR/helpers/kwinshot"
    if command -v g++ >/dev/null 2>&1 && pkg-config --exists Qt6DBus Qt6Gui 2>/dev/null; then
        # set -e does not reach inside an if-condition, so cd failing has to say so itself.
        if ( cd "$ks" || exit 1
             # shellcheck disable=SC2046
             g++ -std=c++17 -O2 -fPIC kwinshot.cpp -o kwinshot \
                 $(pkg-config --cflags --libs Qt6DBus Qt6Gui) ); then
            ok "kwinshot"
            record binary "$ks/kwinshot"
            # `qs -p <checkout>` runs the checkout's own copy, and KWin grants per
            # executable, so that binary has to exist too and gets its own grant.
            if [ "$RICE_P" != "$SHELL_DIR_P" ]; then
                cp -f "$ks/kwinshot" "$RICE/helpers/kwinshot/kwinshot" \
                    || warn "no copy in $RICE — a \`qs -p\` shell stays on Spectacle"
            fi
            install_kwinshot_grant
        else
            warn "kwinshot did not build — the overlay's freeze stays on Spectacle"
            drop_kwinshot_grants
        fi
    else
        warn "kwinshot skipped — needs gcc and qt6-base; the overlay's freeze stays on Spectacle"
        drop_kwinshot_grants
    fi
}

KWINSHOT_GRANT="org.serpantinum.kwinshot.desktop"
KWINSHOT_GRANT_DEV="org.serpantinum.kwinshot-dev.desktop"

write_kwinshot_grant() {   # write_kwinshot_grant <basename> <absolute exe>
    local tmpl="$RICE/extra/$KWINSHOT_GRANT" body
    [ -r "$tmpl" ] || { warn "$tmpl is missing — no ScreenShot2 grant"; return 1; }
    body="$(cat "$tmpl")"
    mkdir -p "$APPS"
    printf '%s\n' "${body//@KWINSHOT@/$2}" > "$APPS/$1"
    chmod 644 "$APPS/$1"
    record desktop "$APPS/$1"
}

# KWin matches the grant by executable and takes the first service naming it, so there is
# one file per binary: the installed helper, and the checkout's for a `qs -p` shell.
install_kwinshot_grant() {
    resolve_paths
    write_kwinshot_grant "$KWINSHOT_GRANT" "$SHELL_DIR/helpers/kwinshot/kwinshot" || return 0
    local covers="$SHELL_NAME"
    # Tracks the checkout's copy instead of being written blind: a grant naming a binary
    # that is not there is inert and says nothing about why.
    if [ "$RICE_P" != "$SHELL_DIR_P" ] && [ -x "$RICE/helpers/kwinshot/kwinshot" ]; then
        write_kwinshot_grant "$KWINSHOT_GRANT_DEV" "$RICE/helpers/kwinshot/kwinshot"
        covers="$covers + this checkout"
    else
        rm -f "$APPS/$KWINSHOT_GRANT_DEV"
    fi
    command -v kbuildsycoca6 >/dev/null 2>&1 && kbuildsycoca6 >/dev/null 2>&1 || true
    ok "ScreenShot2 grant -> $(tilde "$APPS") ($covers)"
}

# A grant must not outlive the binary it names, or it is inert and unexplained.
drop_kwinshot_grants() {
    [ -e "$APPS/$KWINSHOT_GRANT" ] || [ -e "$APPS/$KWINSHOT_GRANT_DEV" ] || return 0
    rm -f "$APPS/$KWINSHOT_GRANT" "$APPS/$KWINSHOT_GRANT_DEV"
    command -v kbuildsycoca6 >/dev/null 2>&1 && kbuildsycoca6 >/dev/null 2>&1 || true
    skip "revoked the stale ScreenShot2 grant"
}

# ── core ─────────────────────────────────────────────────────────────────────
# Anything in the live tree that the source does not carry is either the user's (helpers/.env,
# gitignored, and no clone can bring it back) or a file a newer commit dropped. Only the first
# kind comes back after the replace.
user_file() {   # user_file <path relative to the tree>
    case "$(basename -- "$1")" in .*) return 0 ;; esac
    git -C "$RICE" check-ignore -q -- "$1" 2>/dev/null
}

stash_user_files() {   # stash_user_files <dir>
    local keep="$1" rel
    while IFS= read -r -d '' rel; do
        rel="${rel#./}"
        [ -e "$RICE/$rel" ] && continue
        user_file "$rel" || continue
        mkdir -p "$keep/$(dirname -- "$rel")"
        cp -a -- "$SHELL_DIR/$rel" "$keep/$rel"
    done < <(cd -P -- "$SHELL_DIR" 2>/dev/null && find . -name __pycache__ -prune -o -type f -print0)
    return 0
}

copy_shell() {
    # Nothing here is user-editable — settings live in ~/.config/quickshell/settings.json
    # and state in ~/.local/state — so the tree is replaced whole.
    guard_shell_dir
    local keep=""
    if [ -d "$SHELL_DIR" ]; then
        keep="$(mktemp -d "${TMPDIR:-/tmp}/serpantinum-keep.XXXXXX")"
        stash_user_files "$keep"
        backup_managed "$SHELL_DIR"
    fi
    mkdir -p "$SHELL_DIR"
    # Runtime only: extra/ and plasma/ are installer input, not part of the shell.
    cp -a "$RICE/shell.qml" "$RICE/modules" "$RICE/services" "$RICE/helpers" "$RICE/kwin" \
          "$RICE/LICENSE" "$RICE/NOTICE" "$SHELL_DIR"
    if [ -n "$keep" ]; then
        # Kept on failure: the message names it, so it has to still be there to look in.
        if cp -a -- "$keep/." "$SHELL_DIR" 2>/dev/null; then
            rm -rf -- "$keep"
        else
            warn "could not restore your own files under helpers/ — they are still in $keep, and nothing here will remove them"
        fi
    fi
    find "$SHELL_DIR" -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null || true
    # kpackagetool6 owns the tabbox package; KWin only reads its own data dir.
    rm -rf -- "$SHELL_DIR/kwin/tabbox"
    record_tree shell "$SHELL_DIR"
}

install_screencast_grant() {
    rm -f "$APPS/org.quickshell.mj0x0.desktop"   # pre-rename installs, on update too
    # The grant is per executable: KWin only binds its screencast protocol for a client
    # whose installed desktop file lists the interface, and caches the verdict per connection.
    install -Dm644 "$RICE/extra/org.quickshell.serpantinum.desktop" \
                   "$APPS/org.quickshell.serpantinum.desktop"
    command -v kbuildsycoca6 >/dev/null 2>&1 && kbuildsycoca6 >/dev/null 2>&1 || true
    record desktop "$APPS/org.quickshell.serpantinum.desktop"
    ok "screencast grant -> $(tilde "$APPS") (restart Quickshell before the dock previews work)"
    note_restart "the screencast grant — KWin caches the verdict per connection, so dock previews need a fresh one"
}

install_core() {
    head1 "Shell"

    # A default config at quickshell/shell.qml makes Quickshell ignore every named one.
    local default_cfg="${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/shell.qml"
    [ -e "$default_cfg" ] && warn "$default_cfg exists — Quickshell ignores named configs while it does"

    copy_shell
    ok "shell -> $(tilde "$SHELL_DIR")  (run it with: qs -c $SHELL_NAME)"

    install_screencast_grant

    # Without this every colour resolves to "transparent" and the shell renders invisible.
    local colors="$HOME/.local/state/quickshell/generated/colors.json"
    if [ -s "$colors" ]; then
        skip "colours already generated, left alone"
    else
        install -Dm644 "$RICE/extra/default-colors.json" "$colors"
        record seed "$colors"
        ok "seed palette -> $(tilde "$colors") (replaced by your first theme generation)"
    fi

    write_autostart_set
}

write_autostart_set() {
    mkdir -p "$AUTOSTART"
    write_autostart quickshell-panel "Quickshell Panel" \
        "/usr/bin/quickshell -n -c $SHELL_NAME"
    write_autostart focustime-daemon "FocusTime Daemon" \
        "$SHELL_DIR/modules/focustime/launch_daemon.sh"
    write_autostart cliphist-store "cliphist clipboard capture" \
        "$SHELL_DIR/helpers/cliphist-daemon.sh"
    ok "autostart entries -> $(tilde "$AUTOSTART")"
}

write_autostart() {   # write_autostart <basename> <name> <exec>
    cat > "$AUTOSTART/$1.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=$2
Exec=$3
Terminal=false
NoDisplay=true
X-KDE-autostart-after=plasma-workspace
X-GNOME-Autostart-enabled=true
EOF
    record autostart "$AUTOSTART/$1.desktop"
}

# One application with an action per command, all unbound. That desktop file is the whole
# component, so this never goes near kglobalshortcutsrc and cannot clobber a bound key.
install_shortcuts() {
    head1 "Shortcuts"
    local scheme="$RICE/extra/kde/shortcuts.conf"
    local file="$KGA/org.serpantinum.shell.desktop"
    local twin="$APPS/org.serpantinum.shell.desktop"
    [ -r "$scheme" ] || { warn "$scheme is missing — no global shortcuts"; return 0; }
    mkdir -p "$KGA" "$APPS" 2>/dev/null || { warn "cannot create $KGA — skipping global shortcuts"; return 0; }

    local icons="${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/scalable/apps"
    if mkdir -p "$icons" 2>/dev/null && cp "$RICE/extra/kde/serpantinum.svg" "$icons/" 2>/dev/null; then
        chmod 644 "$icons/serpantinum.svg"
        record shortcut "$icons/serpantinum.svg"
    else
        warn "could not install the icon — the entry falls back to a generic one"
    fi

    python3 - "$scheme" "$SHELL_NAME" "$SHELL_DIR" "$RICE" "$APPS" "$KGA" <<'PY' \
        || { warn "could not build the shortcut actions"; return 0; }
import configparser, os, shlex, sys

scheme, shell_name, shell_dir, rice, apps, kga = sys.argv[1:7]

def subst(s):
    return s.replace("@SHELL_NAME@", shell_name).replace("@SHELL_DIR@", shell_dir)

cp = configparser.RawConfigParser(strict=False)
cp.optionxform = str
cp.read(scheme, encoding="utf-8")
actions = [(slug, cp[slug].get("Name", slug), subst(cp[slug].get("Exec", "")),
            cp[slug].get("Suggested", "")) for slug in sorted(cp.sections())]

# NoDisplay, X-KDE-Shortcuts and X-KDE-GlobalShortcutType are all absent on purpose: each
# one either misfiles the group out of Applications or ships an action already bound.
out = ["[Desktop Entry]",
       "Type=Application",
       "Name=Serpantinum",
       "Icon=serpantinum",
       "Exec=" + subst("qs -c @SHELL_NAME@ ipc call settings toggle"),
       "StartupNotify=false",
       "Actions=" + "".join(slug + ";" for slug, _, _, _ in actions)]
for slug, name, exe, _ in actions:
    out += ["", "[Desktop Action %s]" % slug, "Name=" + name, "Exec=" + exe]
body = "\n".join(out) + "\n"
for d, text, mode in ((kga, "#!/usr/bin/env xdg-open\n" + body, 0o755),
                      (apps, body, 0o644)):
    path = os.path.join(d, "org.serpantinum.shell.desktop")
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(text)
    os.chmod(path, mode)

PY

    [ -f "$file" ] || { warn "$file was not written — no global shortcuts"; return 0; }
    [ -f "$twin" ] || warn "$twin is missing — KDE will file the group under System Services"
    record shortcut "$file" "$twin"
    command -v kbuildsycoca6 >/dev/null 2>&1 && kbuildsycoca6 >/dev/null 2>&1 || true
    local n
    n="$(grep -c '^\[Desktop Action ' "$file" || true)"
    if [ "$n" -lt 2 ] || ! grep -q '^Type=Application$' "$file" \
       || grep -qE '^(NoDisplay|X-KDE-Shortcuts|X-KDE-GlobalAccel-CommandShortcut|X-KDE-GlobalShortcutType)=' "$file"; then
        warn "$file looks wrong — KDE would file it under the wrong section"
    fi
    ok "$n actions -> $(tilde "$file"), none of them bound"
    say "      $DIM""Bind them in System Settings -> Shortcuts -> Applications, group \"Serpantinum\".""$O"
    note_logout "the $n Serpantinum shortcut actions — kglobalacceld scans that directory once at login"
}

# Deletes come from the manifest's own record of what we shipped last time, never from a
# directory diff: ~/.config/matugen also holds the user's own templates.
prune_matugen() {
    local dest="$1" gone
    [ -s "$MANIFEST" ] || return 0
    while IFS= read -r -d '' gone; do
        [ -n "$gone" ] || continue
        rm -f -- "$gone"
        skip "dropped upstream: $(tilde "$gone")"
    done < <(python3 - "$MANIFEST" "$RICE/extra/matugen" "$dest" <<'PY'
import json, os, sys

manifest, src, dest = sys.argv[1:4]
try:
    with open(manifest, encoding="utf-8") as fh:
        doc = json.load(fh)
except (OSError, ValueError):
    sys.exit(0)
out = []
for f in (doc.get("files") or []) if isinstance(doc, dict) else []:
    if not isinstance(f, dict) or f.get("kind") != "matugen":
        continue
    p = f.get("path")
    if not isinstance(p, str) or not p.startswith(dest + os.sep):
        continue
    if not os.path.exists(os.path.join(src, os.path.relpath(p, dest))) and os.path.isfile(p):
        out.append(p)
sys.stdout.write("\0".join(out))
PY
)
    return 0
}

install_matugen() {
    head1 "matugen"
    command -v matugen >/dev/null 2>&1 || warn "matugen is not installed; this only stages the files"
    local dest="$HOME/.config/matugen"
    mkdir -p "$dest"
    prune_matugen "$dest"
    cp -r "$RICE/extra/matugen/." "$dest/"
    find "$dest" -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null || true
    chmod +x "$dest/matugen-plasma-hook.sh" "$dest/render-config.py" "$dest/post-hook-scripts/"*.sh 2>/dev/null || true
    record_matugen "$dest"
    ok "app catalog, templates, themes and the Plasma hook -> $(tilde "$dest")"
    [ -f "$dest/config.toml" ] \
        && skip "config.toml is no longer read: pick apps in Settings -> Appearance -> Application themes; custom tables go in $dest/user.toml"

    # The pywalfox template writes colors.json, but `pywalfox update` pushes it to a
    # LIVE extension through a native messaging host that only `pywalfox install` creates.
    if command -v pywalfox >/dev/null 2>&1; then
        pywalfox install >/dev/null 2>&1 && ok "pywalfox native messaging host installed" \
            || warn "pywalfox install failed; Firefox will not update live"
    fi
    say "      $DIM""Pick the apps to theme in Settings -> Appearance -> Application themes.""$O"
}

# ── extras ───────────────────────────────────────────────────────────────────
extra_lockscreen() {
    head1 "Plasma lock screen"
    local stock=/usr/share/plasma/shells/org.kde.plasma.desktop
    local dest="${XDG_DATA_HOME:-$HOME/.local/share}/plasma/shells/serpantinum-kde.shell"
    local ours="$RICE/plasma/serpantinum-kde.shell"
    [ -d "$stock" ] || { warn "stock package not found at $stock"; return 0; }

    # Dashboard always; plasma/lockscreen-v1 stays in the tree as a hand-applied rollback.
    # Rebuilt from stock every time: every file we did not write must match the INSTALLED Plasma.
    backup_managed "$dest"
    mkdir -p "$(dirname "$dest")"
    cp -a "$stock" "$dest"
    cp "$ours/metadata.json" "$dest/"
    cp -a "$ours/contents/lockscreen/." "$dest/contents/lockscreen/"
    ok "Dashboard package -> $(tilde "$dest")"
    record extra "$dest"
    EXTRAS_DONE+=(lockscreen)

    kwriteconfig6 --file plasmashellrc --group Shell --key ShellPackage serpantinum-kde.shell
    ok "plasmashellrc [Shell] ShellPackage=serpantinum-kde.shell"
    note_logout "the lock screen package — ksmserver reads ShellPackage at session start"
    say "      $DIM""Re-run after a plasma-desktop update to rebase on the new stock files.""$O"
}

# ── wallpaper plugin ─────────────────────────────────────────────────────────
# Core, not an extra: helpers/set-wallpaper.py sets d.wallpaperPlugin to this id, so
# without the package nothing the picker does ever reaches the desktop.
WALLPAPER_ID=org.serpantinum.wallpaper
WALLPAPER_DEST="${XDG_DATA_HOME:-$HOME/.local/share}/plasma/wallpapers/$WALLPAPER_ID"
WALLPAPER_PLUGIN_OK=0

# Nothing may point a desktop at this plugin on trust: a desktop set to a plugin that is not
# installed draws black. Every exit from install_wallpaper goes through this.
note_wallpaper_plugin() {
    if [ -f "$WALLPAPER_DEST/metadata.json" ]; then WALLPAPER_PLUGIN_OK=1; else WALLPAPER_PLUGIN_OK=0; fi
    return 0
}

install_wallpaper() {
    head1 "Plasma wallpaper plugin"
    local src="$RICE/plasma/$WALLPAPER_ID"
    local id="$WALLPAPER_ID"
    local dest="$WALLPAPER_DEST"
    local out stash=""
    note_wallpaper_plugin
    if ! command -v kpackagetool6 >/dev/null 2>&1; then
        warn "kpackagetool6 is missing (package: kpackage) — the picker has nothing to draw on"
        return 0
    fi
    # Verified before anything is removed: a half-swapped package is a black desktop.
    if [ ! -f "$src/metadata.json" ] || [ ! -f "$src/contents/ui/main.qml" ]; then
        warn "$src is not a complete package — left the installed one alone"
        return 0
    fi
    if [ -d "$dest" ]; then
        stash="$BACKUP_ROOT/$STAMP/$id"
        mkdir -p "$(dirname "$stash")"
        cp -a -- "$dest" "$stash" 2>/dev/null || stash=""
    fi

    # No Version in metadata.json, so --upgrade refuses: remove first, ignore "not installed".
    kpackagetool6 --type Plasma/Wallpaper --remove "$id" >/dev/null 2>&1 || true
    out="$(kpackagetool6 --type Plasma/Wallpaper --install "$src" 2>&1)" || true
    if [ ! -f "$dest/metadata.json" ]; then
        warn "installing $id failed: ${out##*$'\n'}"
        if [ -n "$stash" ] && [ -d "$stash" ]; then
            rm -rf -- "$dest"
            cp -a -- "$stash" "$dest" && warn "put the previous package back — the desktop keeps drawing"
        else
            warn "no wallpaper plugin is installed — the desktop stays black until this succeeds"
        fi
        note_wallpaper_plugin
        return 0
    fi
    record package "$dest"
    prune_backups
    note_wallpaper_plugin
    ok "$id installed"
}

install_tabbox() {
    head1 "KWin task switcher"
    local src="$RICE/kwin/tabbox/serpantinum-tabbox"
    local id=serpantinum-tabbox out
    local dest="${XDG_DATA_HOME:-$HOME/.local/share}/kwin/tabbox/$id"
    if ! command -v kpackagetool6 >/dev/null 2>&1; then
        warn "kpackagetool6 is missing (package: kpackage) — Alt-Tab stays on the KDE switcher"
        return 0
    fi
    # metadata.json carries a Version, so --upgrade works; --install is the first time.
    out="$(kpackagetool6 --type KWin/WindowSwitcher --upgrade "$src" 2>&1)" \
        || out="$(kpackagetool6 --type KWin/WindowSwitcher --install "$src" 2>&1)" \
        || { warn "installing $id failed — Alt-Tab stays on the KDE switcher: ${out##*$'\n'}"; return 0; }
    record package "$dest"
    ok "$id installed"
    # kwinrc alone does not make KWin load it; the KCM is what does.
    say "      $DIM""Pick it in System Settings -> Window Management -> Task Switcher -> Visualization.""$O"
    note_logout "the Serpantinum task switcher — KWin caches the switcher for the whole session"
}

IMG_EXTS_JS="['.png','.jpg','.jpeg','.webp','.avif','.bmp','.gif','.tif','.tiff','.mp4','.mkv','.mov','.webm']"

# Point every desktop at the plugin, carrying over the image it already shows.
select_wallpaper_plugin() {
    local state="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/wallpaper/current"
    local keep="" script
    [ -s "$state" ] && keep="$(head -1 "$state")"

    if [ "$WALLPAPER_PLUGIN_OK" != 1 ]; then
        warn "$WALLPAPER_ID is not installed at $(tilde "$WALLPAPER_DEST") — not pointing your desktops at a plugin that is not there"
        return 0
    fi
    if ! command -v qdbus6 >/dev/null 2>&1 || ! qdbus6 org.kde.plasmashell >/dev/null 2>&1; then
        warn "plasmashell is not answering — pick it by hand in Configure Desktop and Wallpaper"
        return 0
    fi
    ask "Use it on every screen now?" y || {
        skip "left alone — Wallpaper type: Serpantinum, whenever you want it"
        return 0
    }

    script="$(KEEP="$keep" python3 -c 'import json, os, sys
keep = os.environ.get("KEEP", "")
print("var keep = %s;" % json.dumps("file://" + os.path.abspath(keep) if keep else ""))')"
    script="$script
var exts = $IMG_EXTS_JS;
function drawable(u) {
    u = String(u || '').toLowerCase();
    for (var k = 0; k < exts.length; k++)
        if (u.slice(-exts[k].length) === exts[k]) return true;
    return false;
}
var ds = desktops();
for (var i = 0; i < ds.length; i++) {
    var d = ds[i];
    if (d.screen === -1) continue;
    var img = keep;
    if (!img) {
        d.currentConfigGroup = ['Wallpaper', d.wallpaperPlugin, 'General'];
        img = String(d.readConfig('Image') || '');
        if (!drawable(img)) img = '';
    }
    d.wallpaperPlugin = 'org.serpantinum.wallpaper';
    d.currentConfigGroup = ['Wallpaper', 'org.serpantinum.wallpaper', 'General'];
    if (img) d.writeConfig('Image', img);
}"
    # Setting the plugin a desktop already has is a no-op, and a reinstall is only picked up when
    # the wallpaper is re-created. Bouncing within one script collapses too, so this is its own call.
    qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "var ds = desktops();
for (var i = 0; i < ds.length; i++)
    if (ds[i].screen !== -1 && ds[i].wallpaperPlugin === 'org.serpantinum.wallpaper') ds[i].wallpaperPlugin = 'org.kde.image';" >/dev/null 2>&1
    sleep 1
    if qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "$script" >/dev/null 2>&1; then
        ok "every screen is on Serpantinum now"
    else
        warn "plasmashell refused the switch — pick it in Configure Desktop and Wallpaper"
    fi
    note_logout "the Plasma wallpaper plugin — plasmashell caches it for the session (a black desktop means exactly this)"
}

extra_spicetify() {
    head1 "Spicetify theme"
    command -v spicetify >/dev/null 2>&1 || { warn "spicetify is not installed"; return 0; }
    local dest="$HOME/.config/spicetify/Themes/Text"
    mkdir -p "$dest"
    backup_user "$dest/user.css"
    cp "$RICE/extra/spicetify/Themes/Text/user.css" "$dest/user.css"
    [ -f "$dest/color.ini" ] || cp "$RICE/extra/spicetify/Themes/Text/color.ini" "$dest/color.ini"
    record extra "$dest/user.css"
    EXTRAS_DONE+=(spicetify)
    ok "Text theme -> $(tilde "$dest")"
    spicetify config current_theme Text color_scheme "" inject_css 1 replace_colors 1 >/dev/null
    if spicetify apply >/dev/null 2>&1; then
        ok "applied"
    else
        warn "spicetify apply failed; run it yourself once Spotify is closed"
    fi
}

extra_obsidian() {
    head1 "Obsidian dashboard"
    local vault="${1:-}"
    # Obsidian's own registry rather than a question. Several vaults: the one last opened.
    [ -n "$vault" ] || vault="$(python3 - <<'PY'
import json, os
try:
    v = json.load(open(os.path.expanduser("~/.config/obsidian/obsidian.json")))["vaults"]
except Exception:
    raise SystemExit
best = sorted(v.values(), key=lambda x: x.get("ts") or 0)
if best:
    print(best[-1].get("path") or "")
PY
)"
    [ -n "$vault" ] || { skip "no Obsidian vault registered — run ./install.sh obsidian <vault> to add it"; return 0; }
    vault="${vault/#\~/$HOME}"
    [ -d "$vault/.obsidian" ] || { warn "$vault is not an Obsidian vault"; return 0; }

    backup_user "$vault/Dashboard.md"
    cp "$RICE/extra/obsidian/Dashboard.md" "$vault/Dashboard.md"
    mkdir -p "$vault/.obsidian/snippets"
    cp "$RICE/extra/obsidian/snippets/"*.css "$vault/.obsidian/snippets/"
    record extra "$vault/Dashboard.md"
    # Named one by one: matugen.css lives in that directory too and is generated, not shipped.
    local snip
    for snip in "$RICE/extra/obsidian/snippets/"*.css; do
        record extra "$vault/.obsidian/snippets/$(basename -- "$snip")"
    done
    EXTRAS_DONE+=(obsidian)
    ok "Dashboard.md and its snippets -> $(tilde "$vault")"

    local writer="$SHELL_DIR/helpers/settings-write.py"
    local settings="${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/settings.json"
    if [ ! -f "$writer" ]; then
        skip "shell not installed — tick Obsidian in Settings -> Appearance -> Application themes and set the vault to $vault"
    elif python3 - "$settings" "$vault" <<'PY' | python3 "$writer"; then
import json, os, sys

path, vault = sys.argv[1], os.path.abspath(sys.argv[2])
home = os.path.expanduser("~")
if vault == home or vault.startswith(home + os.sep):
    vault = "~" + vault[len(home):]
try:
    with open(path, encoding="utf-8") as fh:
        s = json.load(fh)
except FileNotFoundError:
    s = {}
except (OSError, ValueError) as e:
    sys.exit(f"settings.json unreadable: {e}")
if not isinstance(s, dict):
    s = {}
a = s.get("appearance")
if not isinstance(a, dict):
    a = s["appearance"] = {}
apps = a.get("apps") if isinstance(a.get("apps"), list) else []
if "obsidian" not in apps:
    apps.append("obsidian")
a["apps"] = apps
paths = a.get("appPaths") if isinstance(a.get("appPaths"), dict) else {}
paths["obsidian"] = vault
a["appPaths"] = paths
json.dump(s, sys.stdout)
PY
        ok "Obsidian ticked in Application themes, matugen.css renders into this vault"
    else
        warn "could not update settings.json — tick Obsidian in Settings -> Appearance -> Application themes"
    fi

    say "      $DIM""Needs the Dataview plugin with JS queries enabled.""$O"
    say "      $DIM""Enable dashboard.css, dashboard-fullwidth.css and matugen.css in Appearance -> CSS snippets.""$O"
    say "      $DIM""The weather card asks for its own OpenWeather key, in the card.""$O"
}

# ── migrate ──────────────────────────────────────────────────────────────────
# Adopt an install this script did not write: report everything first, change nothing
# until asked. kwinrc is never written here, only read.
run_migrate() {
    head1 "Migrate"
    resolve_paths
    local found=0 link_target="" f line layout
    local autos=() stale=() piles=()

    if [ -L "$SHELL_DIR" ]; then
        link_target="$(readlink -f -- "$SHELL_DIR" 2>/dev/null || true)"
        found=1
    fi

    for f in quickshell-panel focustime-daemon cliphist-store; do
        [ -f "$AUTOSTART/$f.desktop" ] || continue
        line="$(grep -m1 '^Exec=' "$AUTOSTART/$f.desktop" 2>/dev/null || true)"
        case "$f" in
            quickshell-panel)
                case "$line" in *"-c $SHELL_NAME"*) continue ;; esac ;;
            *)
                case "$line" in "Exec=$SHELL_DIR/"*) continue ;; esac ;;
        esac
        autos+=("$f.desktop  ${line#Exec=}")
        found=1
    done

    # Not in here: ~/.config/matugen/config.toml. Nothing ships one, so nothing re-creates it,
    # and it may still hold the user's own tables — it is reported below and left alone.
    local relics=(
        "$APPS/org.quickshell.mj0x0.desktop"
        "${XDG_DATA_HOME:-$HOME/.local/share}/plasma/shells/mj0x0.shell"
    )
    for f in "${relics[@]}"; do
        [ -e "$f" ] || continue
        stale+=("$f")
        found=1
    done

    # A grant whose executable is gone is inert and says nothing about why.
    for f in "$KWINSHOT_GRANT" "$KWINSHOT_GRANT_DEV"; do
        [ -f "$APPS/$f" ] || continue
        line="$(grep -m1 '^Exec=' "$APPS/$f" 2>/dev/null || true)"
        line="${line#Exec=}"
        [ -x "${line%% *}" ] && continue
        stale+=("$APPS/$f")
        found=1
    done

    while IFS= read -r -d '' f; do
        piles+=("$f")
        found=1
    done < <(find "${XDG_DATA_HOME:-$HOME/.local/share}/plasma/shells" -maxdepth 1 \
                  -name 'serpantinum-kde.shell.bak.*' -print0 2>/dev/null
             find "$HOME/.local/state" -maxdepth 1 \
                  -name 'serpantinum-shortcuts-backup-*' -print0 2>/dev/null)

    layout=""
    if command -v kreadconfig6 >/dev/null 2>&1; then
        layout="$(kreadconfig6 --file kwinrc --group TabBox --key LayoutName 2>/dev/null || true)"
    fi

    if [ "$found" = 0 ] && { [ -z "$layout" ] || [ "$layout" = serpantinum-tabbox ]; }; then
        ok "nothing from an older install to adopt"
        return 0
    fi

    say "  $DIM""Found, and nothing is changed until you say so:""$O"
    if [ -n "$link_target" ]; then
        warn "$(tilde "$SHELL_DIR") is a symlink to ${link_target:-nowhere}, not an installed copy"
    fi
    if [ -f "$HOME/.config/matugen/config.toml" ]; then
        skip "~/.config/matugen/config.toml is no longer read, and nothing here deletes it: your own tables may still be in it — move them to user.toml, then remove it yourself"
    fi
    if [ ${#autos[@]} -gt 0 ]; then
        warn "${#autos[@]} autostart entries do not start the installed shell:"
        printf '      %s\n' "${autos[@]}"
    fi
    if [ ${#stale[@]} -gt 0 ]; then
        warn "${#stale[@]} files from older installs:"
        printf '      %s\n' "${stale[@]}"
    fi
    if [ ${#piles[@]} -gt 0 ]; then
        skip "${#piles[@]} old backup directories:"
        printf '      %s\n' "${piles[@]}"
    fi
    if [ -n "$layout" ] && [ "$layout" != serpantinum-tabbox ] \
       && [ -d "${XDG_DATA_HOME:-$HOME/.local/share}/kwin/tabbox/$layout" ]; then
        warn "Alt-Tab is on the \"$layout\" switcher package, not serpantinum-tabbox"
        say "      $DIM""That package is left exactly where it is: removing it reverts Alt-Tab to KDE's.""$O"
        say "      $DIM""Re-pick the switcher in System Settings -> Window Management -> Task Switcher, then delete it yourself. This script never writes kwinrc.""$O"
    fi

    local changed=0
    # guard_shell_dir still refuses when the link points at this very checkout; this only
    # spares the user being asked about the same link twice.
    if [ -n "$link_target" ] && ask "Replace the symlink with a real installed copy?" n; then
        SHELL_LINK_OK=1
        copy_shell
        write_autostart_set
        changed=1
        ok "shell -> $(tilde "$SHELL_DIR")"
    fi
    if [ ${#autos[@]} -gt 0 ] && [ "$changed" = 0 ] && ask "Rewrite those autostart entries?" n; then
        write_autostart_set
        changed=1
    fi
    if [ $(( ${#stale[@]} + ${#piles[@]} )) -gt 0 ] \
       && ask "Delete the files and backup directories listed above?" n; then
        for f in "${stale[@]}" "${piles[@]}"; do
            rm -rf -- "$f"
        done
        command -v kbuildsycoca6 >/dev/null 2>&1 && kbuildsycoca6 >/dev/null 2>&1 || true
        changed=1
        ok "removed $(( ${#stale[@]} + ${#piles[@]} )) of them"
    fi
    [ "$changed" = 1 ] && write_manifest
    return 0
}

# Replace the installed shell with this checkout and everything derived from it.
# Leaves autostart, settings and the extras alone.
update_shell() {
    head1 "Update"
    [ -d "$SHELL_DIR" ] || { warn "nothing installed at $SHELL_DIR — run ./install.sh first"; return 1; }
    copy_shell
    ok "shell -> $(tilde "$SHELL_DIR")"
    install_screencast_grant
    install_wallpaper
    install_tabbox
    build_binaries
    install_matugen
    install_shortcuts
    write_manifest
    note_restart "the shell tree itself — popup QML is loaded by URL, so a running shell keeps the old copy"
}

# ── dev loop ─────────────────────────────────────────────────────────────────
# The shell keeps running from ~/.config/quickshell, so the keybinds (which name
# `-c serpantinum-kde`) and the Update page both keep working, while edits in the
# checkout still land immediately. The alternative — running the checkout directly —
# costs every IPC shortcut, since no instance answers to that config name then.
dev_sync() {
    rsync -a --exclude __pycache__ --exclude '.env' --exclude 'tabbox/' \
          "$RICE/shell.qml" "$RICE/modules" "$RICE/services" "$RICE/helpers" "$RICE/kwin" \
          "$SHELL_DIR/"
}

run_dev() {
    head1 "Dev loop"
    local b
    for b in rsync inotifywait; do
        command -v "$b" >/dev/null 2>&1 \
            || die "$b is missing — install rsync and inotify-tools for the dev loop"
    done
    [ -d "$SHELL_DIR" ] || die "nothing installed at $(tilde "$SHELL_DIR") — run ./install.sh first"
    resolve_paths
    [ "$RICE_P" != "$SHELL_DIR_P" ] \
        || die "the installed shell IS this checkout — there is nothing to sync"

    dev_sync || die "the first sync failed; nothing is watching"
    qs -c "$SHELL_NAME" ipc call topbar forceReload >/dev/null 2>&1 || true
    ok "$(tilde "$RICE") -> $(tilde "$SHELL_DIR"), reloaded"
    say "  watching shell.qml, modules, services, helpers, kwin — Ctrl-C to stop"
    say "      $DIM""Not synced: kwin/tabbox and plasma/ — those need kpackagetool6 and a logout.""$O"
    say "      $DIM""helpers/.env is left alone, and Install in Settings -> Update replaces all of this.""$O"

    # One short-lived watcher per change, never a resident one: a long-lived child here
    # outlives the loop and joins the orphan pile the shell already has a history of.
    while inotifywait -q -r -e close_write,create,delete,move \
            --exclude '(/\.git/|__pycache__|\.swp$|~$|/\.#)' \
            "$RICE/shell.qml" "$RICE/modules" "$RICE/services" "$RICE/helpers" "$RICE/kwin" \
            >/dev/null 2>&1; do
        sleep 0.3   # one save fires several events; let the burst finish
        if dev_sync; then
            qs -c "$SHELL_NAME" ipc call topbar forceReload >/dev/null 2>&1 || true
            printf '  %s↻%s %s reloaded\n' "$GRN" "$O" "$(date +%H:%M:%S)"
        else
            warn "sync failed — the shell still has the last good copy"
        fi
    done
}

main() {
    case "${ARGS[0]:-}" in
        check)      check_deps ;;
        deps)       check_deps --offer ;;
        core)       check_deps --offer; install_core; install_shortcuts; install_wallpaper
                    select_wallpaper_plugin; install_tabbox; build_binaries; install_matugen
                    write_manifest ;;
        update)     update_shell ;;
        migrate)    run_migrate ;;
        dev)        run_dev ;;
        lockscreen) extra_lockscreen ;;
        wallpaper)  install_wallpaper; select_wallpaper_plugin ;;
        shortcuts)  install_shortcuts ;;
        spicetify)  extra_spicetify ;;
        obsidian)   extra_obsidian "${ARGS[1]:-}" ;;
        matugen)    install_matugen ;;
        tabbox)     install_tabbox ;;
        "")         check_deps --offer; install_core; install_shortcuts; install_wallpaper
                    select_wallpaper_plugin; install_tabbox; build_binaries; install_matugen
                    extra_lockscreen; extra_spicetify; extra_obsidian; write_manifest
                    head1 "Done"
                    say "  Start it now:  qs -n -c $SHELL_NAME"
                    say "  $DIM""It also starts with the session from now on.""$O" ;;
        *)          usage; exit 1 ;;
    esac
    print_followup
}

main
