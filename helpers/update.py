#!/usr/bin/env python3
"""Update the installed shell from the persistent clone. The only thing in this
project that runs git.

    update.py status    what is installed and what the clone already knows (offline)
    update.py check     the same, after a network fetch
    update.py log       the commits between the installed commit and the remote
    update.py plan      what an apply would touch, and what it cannot do
    update.py apply     the file-only, no-root part of an install

Every subcommand prints one JSON object on stdout and exits 0 even when it
failed: the reason is in "error". apply streams one progress object per line and
finishes with a single {"final": true, ...}. A non-zero exit means this helper
itself broke. Nothing here reads stdin, runs sudo, or touches a package manager.
"""
import argparse
import configparser
import ctypes
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from datetime import datetime, timezone

HOME = os.path.expanduser("~")
CONFIG_HOME = os.environ.get("XDG_CONFIG_HOME") or os.path.join(HOME, ".config")
DATA_HOME = os.environ.get("XDG_DATA_HOME") or os.path.join(HOME, ".local", "share")

SHELL_NAME = "serpantinum-kde"
SLUG = "mj0x0/serpantinum-kde"
BRANCH = "main"
# --branch: track something other than what was installed. Meant for testing an update
# before it reaches main, so apply treats a move onto a different branch as legitimate
# rather than as a rewritten history.
OVERRIDE_BRANCH = ""

# $HOME, not XDG_STATE_HOME: Quickshell's Caching hardcodes it, so install.sh does too.
MANIFEST = os.path.join(HOME, ".local", "state", "quickshell", "update", "manifest.json")
DEFAULT_SHELL_DIR = os.path.join(CONFIG_HOME, "quickshell", SHELL_NAME)
DEFAULT_SRC_DIR = os.path.join(DATA_HOME, SHELL_NAME, "src")

# install.sh drops this at the root of the clone it created, and only there.
MANAGED_MARKER = ".serpantinum-managed"

APPS = os.path.join(DATA_HOME, "applications")
KGA = os.path.join(DATA_HOME, "kglobalaccel")
ICONS = os.path.join(DATA_HOME, "icons", "hicolor", "scalable", "apps")
AUTOSTART = os.path.join(HOME, ".config", "autostart")
MATUGEN_DIR = os.path.join(HOME, ".config", "matugen")
WALLPAPER_PKG_DIR = os.path.join(DATA_HOME, "plasma", "wallpapers", "org.serpantinum.wallpaper")
TABBOX_PKG_DIR = os.path.join(DATA_HOME, "kwin", "tabbox", "serpantinum-tabbox")

SHORTCUT_FILE = "org.serpantinum.shell.desktop"
SCREENCAST_GRANT = "org.quickshell.serpantinum.desktop"
KWINSHOT_GRANT = "org.serpantinum.kwinshot.desktop"
KWINSHOT_GRANT_DEV = "org.serpantinum.kwinshot-dev.desktop"

TREE_ITEMS = ["shell.qml", "modules", "services", "helpers", "kwin", "LICENSE", "NOTICE"]
# Only these prove the clone is really the shell. Everything else in TREE_ITEMS is staged
# when present and skipped when not, so a release that DROPS a directory stays applicable
# by the updater shipped before it — otherwise self-update needs a terminal to recover.
CORE_ITEMS = ["shell.qml", "modules", "services", "helpers"]
BINARY_RELS = [os.path.join("helpers", "kholidays", "khdump"),
               os.path.join("helpers", "kwinshot", "kwinshot")]
OWNED_KINDS = {"shell", "matugen", "desktop", "autostart", "shortcut", "package", "binary"}

GIT_ENV = dict(os.environ, GIT_TERMINAL_PROMPT="0", GIT_ASKPASS="/bin/true",
               GIT_OPTIONAL_LOCKS="0", LC_ALL="C")
FETCH_TIMEOUT = 90
CHECKOUT_TIMEOUT = 600
APPLY_STEPS = 10

AUTOSTART_ENTRIES = [
    ("quickshell-panel", "Quickshell Panel", "/usr/bin/quickshell -n -c " + SHELL_NAME),
    ("focustime-daemon", "FocusTime Daemon", "@SHELL_DIR@/modules/focustime/launch_daemon.sh"),
    ("cliphist-store", "cliphist clipboard capture", "@SHELL_DIR@/helpers/cliphist-daemon.sh"),
]

# First match wins; the key is what the UI groups by.
GROUPS = [
    ("tabbox", "KWin task switcher", ["kwin/tabbox/"]),
    ("wallpaper", "Plasma wallpaper plugin", ["plasma/org.serpantinum.wallpaper/"]),
    ("matugen", "matugen templates and themes", ["extra/matugen/"]),
    ("shortcuts", "KDE shortcut actions", ["extra/kde/"]),
    ("grants", "KWin capture grants", ["extra/org.quickshell.serpantinum.desktop",
                                       "extra/org.serpantinum.kwinshot.desktop"]),
    ("binary", "Compiled helpers", ["helpers/kholidays/", "helpers/kwinshot/"]),
    ("shell", "Shell tree", ["shell.qml", "modules/", "services/", "helpers/",
                             "kwin/listener.js", "kwin/ws-listener.js", "LICENSE", "NOTICE"]),
    ("extras", "Optional extras (installed by hand)",
     ["extra/spicetify/", "extra/obsidian/", "plasma/serpantinum-kde.shell/",
      "plasma/lockscreen-v1/", "extra/default-colors.json"]),
    ("installer", "The installer itself", ["install.sh"]),
    ("docs", "Documentation", ["README.md", "CONTRIBUTING.md", "docs/", "extra/README.md",
                               "plasma/README.md"]),
]
APPLIED_GROUPS = {"tabbox", "wallpaper", "matugen", "shortcuts", "grants", "binary", "shell"}

LOGOUT_TABBOX = "the KWin task switcher package"
LOGOUT_WALLPAPER = "the Plasma wallpaper plugin"
LOGOUT_SHORTCUTS = "the global shortcut actions"
LOGOUT_WHY = {
    LOGOUT_TABBOX: "KWin caches the switcher for the whole session",
    LOGOUT_WALLPAPER: "plasmashell only picks up a reinstall after a logout",
    LOGOUT_SHORTCUTS: "kglobalacceld scans that directory once at login",
}


class Handled(Exception):
    """A failure the caller should render, not a crash."""


class NotInstalled(Handled):
    """No manifest at all: an expected state, not a failure."""


# ── process plumbing ─────────────────────────────────────────────────────────
def run(argv, timeout=None, env=None):
    cmd = (["timeout", str(timeout)] if timeout else []) + list(argv)
    try:
        return subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True,
                              text=True, env=env)
    except OSError as exc:
        raise Handled("could not run %s: %s" % (argv[0], exc))


def last_line(text):
    lines = [l.strip() for l in (text or "").splitlines() if l.strip()]
    return lines[-1] if lines else ""


def git(src, *args, timeout=None, check=True):
    proc = run(["git", "-C", src] + list(args), timeout=timeout, env=GIT_ENV)
    if check and proc.returncode != 0:
        if timeout and proc.returncode == 124:
            raise Handled("git %s timed out after %ss — no network, or the remote is slow"
                          % (args[0], timeout))
        raise Handled("git %s failed: %s" % (args[0], last_line(proc.stderr) or
                                             ("exit %d" % proc.returncode)))
    return proc


def which(name):
    return shutil.which(name)


def aur_helper():
    for name in ("paru", "yay", "pikaur"):
        if which(name):
            return name
    return ""


def tree_root():
    return os.path.dirname(os.path.dirname(os.path.realpath(__file__)))


def utc_now():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


# ── manifest ─────────────────────────────────────────────────────────────────
def load_manifest():
    try:
        with open(MANIFEST, encoding="utf-8") as fh:
            data = json.load(fh)
    except FileNotFoundError:
        raise NotInstalled("no install manifest at %s — this shell was not installed by "
                           "install.sh, so there is nothing to update" % MANIFEST)
    except (OSError, ValueError) as exc:
        raise Handled("the install manifest at %s is unreadable: %s" % (MANIFEST, exc))
    if not isinstance(data, dict):
        raise Handled("the install manifest at %s is not a JSON object" % MANIFEST)
    if data.get("schema") != 1:
        raise Handled("the install manifest is schema %r, this helper speaks 1"
                      % (data.get("schema"),))
    return data


def manifest_files(man, kinds=None):
    out = []
    for entry in man.get("files") or []:
        if not isinstance(entry, dict):
            continue
        path, kind = str(entry.get("path") or ""), str(entry.get("kind") or "")
        if not path:
            continue
        if kinds is None or kind in kinds:
            out.append((path, kind))
    return out


def write_manifest(man):
    directory = os.path.dirname(MANIFEST)
    os.makedirs(directory, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=directory, prefix=".manifest-", suffix=".json")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(man, fh, indent=2, ensure_ascii=False, sort_keys=True)
            fh.write("\n")
        os.replace(tmp, MANIFEST)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


# ── status ───────────────────────────────────────────────────────────────────
def empty_status():
    return {"installedCommit": "", "installedShort": "", "branch": BRANCH, "slug": SLUG,
            "srcDir": "", "shellDir": "", "srcClean": False, "remoteCommit": "",
            "remoteShort": "", "behind": 0, "ahead": 0, "lastFetch": "", "detached": False,
            "detachedReason": "", "manifestPresent": False, "compared": False,
            "compareError": "", "fetchError": "", "installedBranch": BRANCH,
            "branchOverridden": False, "branches": []}


def update_blocked(src, shell_dir):
    """The one predicate status and apply share: why this install cannot be updated in
    place. Empty means apply may proceed."""
    if os.path.islink(shell_dir):
        return ("%s is a symlink to a checkout — update that checkout with git instead; "
                "replacing it here would delete it" % shell_dir)
    if not os.path.isdir(shell_dir):
        return "nothing installed at %s — run install.sh first" % shell_dir
    if os.path.realpath(tree_root()) != os.path.realpath(shell_dir):
        return ("this shell runs from %s, but the updater manages %s — updates stay off "
                "until the shell runs from it" % (tree_root(), shell_dir))
    # An empty srcDir is install.sh saying "installed from a checkout, no managed clone".
    # Never fall back to the default path: a leftover clone there is someone else's tree.
    if not src:
        return ("this install came from a checkout rather than from a managed clone — "
                "update that checkout with git instead")
    if not os.path.isdir(os.path.join(src, ".git")):
        return "no clone at %s — reinstall to recreate it" % src
    if not os.path.isfile(os.path.join(src, MANAGED_MARKER)):
        return ("%s carries no %s, so it is not the clone install.sh created — it is a "
                "working repo, and nothing here will run git in it; reinstall to create "
                "the managed clone" % (src, MANAGED_MARKER))
    return ""


def installed_branch(man):
    return str(man.get("branch") or BRANCH)


def wanted_branch(man):
    """What to track now. Differs from installed_branch only when --branch was passed."""
    return OVERRIDE_BRANCH or installed_branch(man)


def remote_branches(src):
    proc = git(src, "for-each-ref", "--format=%(refname:strip=3)",
               "refs/remotes/origin", check=False)
    names = [l.strip() for l in proc.stdout.splitlines() if l.strip() and l.strip() != "HEAD"]
    return sorted(set(names))


def head_blocked(src, target):
    """Shared by status and apply: a HEAD carrying commits the target does not contain.
    Without this in both, the page offers an Install the preflight then refuses."""
    if not target:
        return ""
    head = git(src, "rev-parse", "HEAD", check=False).stdout.strip()
    if not head:
        return ""
    if git(src, "merge-base", "--is-ancestor", head, target, check=False).returncode != 0:
        return ("the clone's HEAD (%s) carries commits that %s does not contain — nothing "
                "here will move past them" % (head[:7], target[:7]))
    return ""


def local_changes(src):
    """Porcelain minus the marker install.sh drops in the clone root: that is ours."""
    keep = [l for l in git(src, "status", "--porcelain").stdout.splitlines()
            if l.strip() and l[3:].strip().strip('"') != MANAGED_MARKER]
    return "\n".join(keep)


def fill_status(out, man):
    out["manifestPresent"] = True
    commit = str(man.get("commit") or "")
    out["installedCommit"] = commit
    out["installedShort"] = commit[:7]
    out["branch"] = wanted_branch(man)
    out["installedBranch"] = installed_branch(man)
    out["branchOverridden"] = out["branch"] != out["installedBranch"]
    out["slug"] = str(man.get("slug") or SLUG)
    out["shellDir"] = str(man.get("shellDir") or DEFAULT_SHELL_DIR)
    out["srcDir"] = str(man.get("srcDir") or "")
    out["detachedReason"] = update_blocked(out["srcDir"], out["shellDir"])
    out["detached"] = out["detachedReason"] != ""
    # Detached is an ordinary answer, not a failure: returning here keeps ok true, so the
    # page renders the reason instead of a red card with a Retry that cannot help.
    if out["detached"]:
        return out

    src = out["srcDir"]
    out["srcClean"] = local_changes(src) == ""

    ref = "refs/remotes/origin/" + out["branch"]
    proc = git(src, "rev-parse", "--verify", "--quiet", ref, check=False)
    remote = proc.stdout.strip()
    if remote:
        out["remoteCommit"] = remote
        out["remoteShort"] = remote[:7]
    else:
        out["compareError"] = ("the clone knows no origin/%s — nothing was compared; run a "
                               "check, or reinstall if the branch is gone upstream"
                               % out["branch"])

    # Pointless across branches: the clone's HEAD is bound to differ from another
    # branch's tip, and a detached checkout cannot orphan anything anyway.
    ahead_of_target = "" if out["branchOverridden"] else head_blocked(src, remote)
    if ahead_of_target:
        out["detachedReason"] = ahead_of_target
        out["detached"] = True
        return out

    if not commit:
        out["compareError"] = ("the manifest records no installed commit — nothing was "
                               "compared")
    elif remote:
        counts = git(src, "rev-list", "--left-right", "--count",
                     "%s...%s" % (commit, remote), check=False)
        parts = counts.stdout.split()
        if len(parts) == 2 and parts[0].isdigit() and parts[1].isdigit():
            out["ahead"], out["behind"] = int(parts[0]), int(parts[1])
            out["compared"] = True
        else:
            out["compareError"] = ("the clone does not have %s, so it cannot say how far "
                                   "behind origin/%s you are — reinstall to recreate it"
                                   % (commit[:7], out["branch"]))

    out["branches"] = remote_branches(src)

    fetch_head = os.path.join(src, ".git", "FETCH_HEAD")
    try:
        stamp = os.path.getmtime(fetch_head)
    except OSError:
        stamp = 0
    if stamp:
        out["lastFetch"] = datetime.fromtimestamp(stamp, timezone.utc).strftime(
            "%Y-%m-%dT%H:%M:%SZ")
    return out


def status_payload(fetch=False):
    out = {"ok": True, "error": ""}
    out.update(empty_status())
    try:
        man = load_manifest()
        if fetch:
            src = str(man.get("srcDir") or "")
            shell_dir = str(man.get("shellDir") or DEFAULT_SHELL_DIR)
            # Consulted BEFORE the fetch: a tree the guard rejects is the user's own repo,
            # and a fetch would write refs and objects into it.
            if not update_blocked(src, shell_dir):
                try:
                    git(src, "fetch", "--quiet", "--prune", "--no-tags", "origin",
                        timeout=FETCH_TIMEOUT)
                except Handled as exc:
                    # Unreachable origin is not a broken install: keep what the clone
                    # already knows and say the check did not land.
                    out["fetchError"] = str(exc)
        fill_status(out, man)
    except NotInstalled as exc:
        out["detached"] = True
        out["detachedReason"] = str(exc)
    except Handled as exc:
        out["ok"] = False
        out["error"] = str(exc)
    return out


def cmd_status(_args):
    return status_payload(fetch=False)


def cmd_check(_args):
    return status_payload(fetch=True)


# ── log ──────────────────────────────────────────────────────────────────────
def cmd_log(_args):
    out = status_payload(fetch=False)
    out["commits"] = []
    if not out["ok"]:
        return out
    installed, remote = out["installedCommit"], out["remoteCommit"]
    if not installed or not remote or installed == remote:
        return out
    fmt = "%H\x1f%h\x1f%s\x1f%aI\x1f%an\x1e"
    # installed..target is empty when the target is not ahead — which a branch picked for
    # testing often is not. Show that branch's own recent history rather than nothing.
    rng = "%s..%s" % (installed, remote)
    if out.get("branchOverridden") and not git(
            out["srcDir"], "rev-list", "--count", rng, check=False).stdout.strip().strip("0"):
        rng = "-20"
    proc = git(out["srcDir"], "log", "--no-color", "--pretty=format:" + fmt,
               rng, remote if rng == "-20" else "--", check=False)
    if proc.returncode != 0:
        out["ok"] = False
        out["error"] = ("the clone does not know both commits: %s"
                        % (last_line(proc.stderr) or "git log failed"))
        return out
    for record in proc.stdout.split("\x1e"):
        record = record.strip("\n")
        if not record:
            continue
        parts = record.split("\x1f")
        if len(parts) != 5:
            continue
        out["commits"].append({"sha": parts[0], "short": parts[1], "subject": parts[2],
                               "date": parts[3], "author": parts[4]})
    return out


# ── plan ─────────────────────────────────────────────────────────────────────
def classify(path):
    for key, _, prefixes in GROUPS:
        for prefix in prefixes:
            if path == prefix or (prefix.endswith("/") and path.startswith(prefix)):
                return key
    return "other"


def changed_paths(src, installed, remote):
    proc = git(src, "diff", "--name-status", "-z", installed, remote, check=False)
    if proc.returncode != 0:
        raise Handled("could not diff %s..%s: %s"
                      % (installed[:7], remote[:7], last_line(proc.stderr) or "git diff failed"))
    fields = [f for f in proc.stdout.split("\0") if f != ""]
    paths, i = [], 0
    while i < len(fields):
        code = fields[i]
        # R/C carry an old path and a new one; everything else carries one.
        step = 3 if code[:1] in ("R", "C") else 2
        if i + step - 1 < len(fields):
            paths.append(fields[i + step - 1])
        i += step
    return paths


def required_entries(text):
    """install.sh's REQUIRED block as {binary: package}."""
    block = re.search(r"^REQUIRED=\(\n(.*?)^\)", text, re.M | re.S)
    if not block:
        return {}
    entries = {}
    for entry in re.findall(r'"([^"]+)"', block.group(1)):
        bits = entry.split(":")
        if len(bits) >= 2 and bits[0] and bits[1]:
            entries[bits[0]] = bits[1]
    return entries


def missing_from_path(entries):
    return sorted(set(pkg for binary, pkg in entries.items() if which(binary) is None))


def blob_text(src, commit, rel):
    # A blob:none clone has no blob for this locally, so `show` hits the promisor remote:
    # bounded, or a black-holing network wedges the page in "Checking for updates".
    proc = git(src, "show", "%s:%s" % (commit, rel), check=False, timeout=FETCH_TIMEOUT)
    return proc.stdout if proc.returncode == 0 else ""


def root_command(missing):
    """The one command the user runs. `pacman -Si` reads the sync DB, so a
    never-synced machine classifies everything as AUR: refresh instead of lying."""
    if not missing:
        return ""
    if which("pacman") is None:
        return ""
    repo, aur = [], []
    for pkg in missing:
        hit = run(["pacman", "-Si", pkg], timeout=30)
        (repo if hit.returncode == 0 else aur).append(pkg)
    if len(missing) > 1 and not repo:
        return "sudo pacman -Syu --needed " + " ".join(missing)
    parts = []
    if repo:
        parts.append("sudo pacman -S --needed " + " ".join(repo))
    if aur:
        helper = aur_helper()
        parts.append("%s -S --needed %s" % (helper or "paru", " ".join(aur)))
    return " && ".join(parts)


def logout_detail(names):
    return [{"artifact": name, "reason": LOGOUT_WHY.get(name, "")} for name in names]


def logout_reasons(touched, counts):
    reasons = []
    if counts.get("tabbox"):
        reasons.append(LOGOUT_TABBOX)
    if "plasma/org.serpantinum.wallpaper/contents/ui/main.qml" in touched:
        reasons.append(LOGOUT_WALLPAPER)
    if "extra/kde/shortcuts.conf" in touched:
        reasons.append(LOGOUT_SHORTCUTS)
    return reasons


def group_counts(paths):
    counts = {}
    for path in paths:
        key = classify(path)
        counts[key] = counts.get(key, 0) + 1
    return counts


def cmd_plan(_args):
    out = status_payload(fetch=False)
    out.update({"fileCount": 0, "needsRoot": False, "missingPackages": [],
                "rootCommand": "", "needsLogout": [], "logoutReasons": [],
                "otherMissingPackages": [], "otherRootCommand": "",
                "needsRestart": False, "groups": []})
    if not out["ok"] or not out["manifestPresent"]:
        return out

    installed, remote = out["installedCommit"], out["remoteCommit"]
    touched = []
    if installed and remote and installed != remote:
        try:
            touched = changed_paths(out["srcDir"], installed, remote)
        except Handled as exc:
            out["ok"] = False
            out["error"] = str(exc)
            return out
    counts = group_counts(touched)

    labels = dict((key, label) for key, label, _ in GROUPS)
    labels["other"] = "Everything else"
    out["groups"] = [{"key": key, "label": labels.get(key, key), "count": counts[key]}
                     for key, _, _ in GROUPS + [("other", "", [])] if counts.get(key)]
    out["fileCount"] = sum(n for key, n in counts.items() if key in APPLIED_GROUPS)

    out["needsLogout"] = logout_reasons(touched, counts)
    out["logoutReasons"] = logout_detail(out["needsLogout"])
    out["needsRestart"] = bool(counts.get("grants")) or any(
        p.startswith("helpers/kwinshot/") for p in touched)

    # Only what this commit range adds or changes can block it; the rest is information.
    before = required_entries(blob_text(out["srcDir"], installed, "install.sh")) \
        if installed else {}
    after = required_entries(blob_text(out["srcDir"], remote, "install.sh")) if remote else {}
    added = dict((b, p) for b, p in after.items() if before.get(b) != p) \
        if (before and after) else {}
    out["missingPackages"] = missing_from_path(added)
    out["needsRoot"] = bool(out["missingPackages"])
    out["rootCommand"] = root_command(out["missingPackages"])

    known = after or required_entries(read_text(os.path.join(out["srcDir"], "install.sh")))
    out["otherMissingPackages"] = [p for p in missing_from_path(known)
                                   if p not in out["missingPackages"]]
    out["otherRootCommand"] = root_command(out["otherMissingPackages"])
    return out


# ── apply ────────────────────────────────────────────────────────────────────
def emit(obj):
    sys.stdout.write(json.dumps(obj) + "\n")
    sys.stdout.flush()


class Progress:
    def __init__(self, total):
        self.total = total
        self.done = 0

    def step(self, phase, message):
        self.done += 1
        emit({"phase": phase, "done": self.done, "total": self.total, "message": message})


def swap_dirs(a, b):
    """Exchange two directories in one syscall, so the live root is never absent.
    Falls back to a move-aside pair when the kernel or filesystem refuses."""
    try:
        libc = ctypes.CDLL(None, use_errno=True)
        libc.renameat2.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_int,
                                   ctypes.c_char_p, ctypes.c_uint]
        libc.renameat2.restype = ctypes.c_int
        if libc.renameat2(-100, os.fsencode(a), -100, os.fsencode(b), 2) == 0:
            return True
    except (AttributeError, OSError, ValueError):
        pass
    return False


def stage_tree(src, stage):
    os.makedirs(stage)
    missing = [n for n in CORE_ITEMS if not os.path.exists(os.path.join(src, n))]
    if missing:
        raise Handled("the clone is missing %s — it is not a complete checkout"
                      % ", ".join(missing))
    for name in TREE_ITEMS:
        source = os.path.join(src, name)
        dest = os.path.join(stage, name)
        if os.path.isdir(source):
            shutil.copytree(source, dest, symlinks=True)
        elif os.path.exists(source):
            shutil.copy2(source, dest)
    for root, dirs, _ in os.walk(stage):
        for name in list(dirs):
            if name == "__pycache__":
                shutil.rmtree(os.path.join(root, name), ignore_errors=True)
                dirs.remove(name)
    shutil.rmtree(os.path.join(stage, "kwin", "tabbox"), ignore_errors=True)


def user_files(src, rels):
    """install.sh's own user_file(): a dot-prefixed name, or one the clone's gitignore
    claims. Everything else absent from the source was dropped upstream. A probe that
    cannot answer keeps the file — resurrecting cruft beats losing the user's data."""
    keep = []
    for rel in rels:
        if os.path.basename(rel).startswith("."):
            keep.append(rel)
            continue
        proc = run(["git", "-C", src, "check-ignore", "-q", "--", rel], env=GIT_ENV)
        if proc.returncode in (0, 128):
            keep.append(rel)
    return keep


def retire_to_backups(retired, keep=3):
    """install.sh keeps the newest three old trees; deleting here instead would destroy in
    one step what an install would have kept. Returns where it landed, or "" on failure."""
    root = os.path.join(DATA_HOME, SHELL_NAME, "backups")
    stamp = datetime.now(timezone.utc).strftime("%Y%m%d-%H%M%S")
    dest = os.path.join(root, stamp, SHELL_NAME)
    try:
        os.makedirs(os.path.dirname(dest), exist_ok=True)
        os.rename(retired, dest)
    except OSError:
        shutil.rmtree(retired, ignore_errors=True)
        return ""
    try:
        stamps = sorted(d for d in os.listdir(root)
                        if os.path.isdir(os.path.join(root, d)))
        for old in stamps[:-keep]:
            shutil.rmtree(os.path.join(root, old), ignore_errors=True)
    except OSError:
        pass
    return dest


def preserve_extras(src, live, stage):
    """Anything in the live tree that the source does not ship and git ignores is the
    user's — helpers/.env above all, which no clone can restore."""
    candidates = []
    for root, dirs, files in os.walk(live):
        dirs[:] = [d for d in dirs if d != "__pycache__"]
        rel_root = os.path.relpath(root, live)
        rel_root = "" if rel_root == "." else rel_root
        if rel_root == os.path.join("kwin", "tabbox") or \
                rel_root.startswith(os.path.join("kwin", "tabbox") + os.sep):
            continue
        for name in files:
            rel = os.path.join(rel_root, name) if rel_root else name
            if not os.path.exists(os.path.join(stage, rel)):
                candidates.append(rel)

    kept = user_files(src, candidates)
    for rel in kept:
        dest = os.path.join(stage, rel)
        os.makedirs(os.path.dirname(dest), exist_ok=True)
        shutil.copy2(os.path.join(live, rel), dest)
    return kept, [r for r in candidates if r not in kept]


def build_binaries(stage, notes):
    """Compiled inside the staged tree, never inside the clone: a modified tracked
    file there breaks the next checkout. Never fatal."""
    if which("g++") is None:
        notes.append("no g++ — the compiled helpers were left as they were")
        return []
    built = []
    jobs = [("kholidays", "khdump", "khdump.cpp",
             ["-I/usr/include/KF6", "-I/usr/include/KF6/KHolidays", "-lKF6Holidays"],
             ["Qt6Core"]),
            ("kwinshot", "kwinshot", "kwinshot.cpp", [], ["Qt6DBus", "Qt6Gui"])]
    for folder, binary, source, extra, modules in jobs:
        workdir = os.path.join(stage, "helpers", folder)
        if not os.path.isfile(os.path.join(workdir, source)):
            continue
        probe = run(["pkg-config", "--exists"] + modules)
        if probe.returncode != 0:
            notes.append("%s skipped — %s is missing" % (binary, " ".join(modules)))
            continue
        flags = run(["pkg-config", "--cflags", "--libs"] + modules)
        argv = (["g++", "-std=c++17", "-O2", "-fPIC", source, "-o", binary]
                + flags.stdout.split() + extra)
        proc = subprocess.run(argv, cwd=workdir, stdin=subprocess.DEVNULL,
                              capture_output=True, text=True)
        if proc.returncode == 0:
            built.append(os.path.join(workdir, binary))
        else:
            notes.append("%s did not build: %s" % (binary, last_line(proc.stderr)))
    return built


def shipped_matugen(src):
    root = os.path.join(src, "extra", "matugen")
    shipped = []
    for base, dirs, files in os.walk(root):
        dirs[:] = [d for d in dirs if d != "__pycache__"]
        for name in files:
            shipped.append(os.path.relpath(os.path.join(base, name), root))
    return root, sorted(shipped)


def sync_matugen(src, previous, written):
    """A merge, never a prune: 13 of this machine's templates are the user's own.
    Deletes come only from what the manifest recorded, so a theme the user added
    is invisible to this function."""
    root, shipped = shipped_matugen(src)
    live = set()
    for rel in shipped:
        dest = os.path.join(MATUGEN_DIR, rel)
        os.makedirs(os.path.dirname(dest), exist_ok=True)
        shutil.copy2(os.path.join(root, rel), dest)
        live.add(dest)
        written.append((dest, "matugen"))
    for name in ("matugen-plasma-hook.sh", "render-config.py"):
        target = os.path.join(MATUGEN_DIR, name)
        if os.path.exists(target):
            os.chmod(target, 0o755)
    hooks = os.path.join(MATUGEN_DIR, "post-hook-scripts")
    if os.path.isdir(hooks):
        for name in os.listdir(hooks):
            if name.endswith(".sh"):
                os.chmod(os.path.join(hooks, name), 0o755)

    removed = 0
    for path, _ in manifest_files(previous, {"matugen"}):
        if path in live:
            continue
        if not path.startswith(MATUGEN_DIR + os.sep):
            continue
        try:
            os.remove(path)
            removed += 1
        except OSError:
            pass
    return len(shipped), removed


def install_tabbox(src, written):
    source = os.path.join(src, "kwin", "tabbox", "serpantinum-tabbox")
    if which("kpackagetool6") is None:
        return "kpackagetool6 is missing — Alt-Tab stays on the KDE switcher"
    if not os.path.isdir(source):
        return "the clone ships no task switcher package"
    args = ["--type", "KWin/WindowSwitcher"]
    proc = run(["kpackagetool6"] + args + ["--upgrade", source], timeout=120)
    if proc.returncode != 0:
        proc = run(["kpackagetool6"] + args + ["--install", source], timeout=120)
    if proc.returncode != 0:
        return "the task switcher package did not install: " + last_line(proc.stderr)
    written.append((TABBOX_PKG_DIR, "package"))
    return ""


def install_wallpaper(src, written):
    """Staged and verified first: a blind remove-then-install leaves every desktop
    with no wallpaper plugin at all if the install half fails."""
    source = os.path.join(src, "plasma", "org.serpantinum.wallpaper")
    if which("kpackagetool6") is None:
        return "kpackagetool6 is missing — the wallpaper plugin was left as it was"
    if not os.path.isdir(source):
        return "the clone ships no wallpaper plugin"

    holding = tempfile.mkdtemp(prefix=".serpantinum-wallpaper-")
    staged = os.path.join(holding, "org.serpantinum.wallpaper")
    backup = os.path.join(holding, "backup")
    try:
        shutil.copytree(source, staged, symlinks=True)
        try:
            with open(os.path.join(staged, "metadata.json"), encoding="utf-8") as fh:
                meta = json.load(fh)
        except (OSError, ValueError) as exc:
            return "the staged wallpaper package is unusable: %s" % exc
        plugin_id = (meta.get("KPlugin") or {}).get("Id")
        if plugin_id != "org.serpantinum.wallpaper":
            return "the staged wallpaper package declares %r" % (plugin_id,)
        if not os.path.isfile(os.path.join(staged, "contents", "ui", "main.qml")):
            return "the staged wallpaper package has no contents/ui/main.qml"

        had = os.path.isdir(WALLPAPER_PKG_DIR)
        if had:
            shutil.copytree(WALLPAPER_PKG_DIR, backup, symlinks=True)
        args = ["--type", "Plasma/Wallpaper"]
        run(["kpackagetool6"] + args + ["--remove", "org.serpantinum.wallpaper"],
            timeout=120)
        proc = run(["kpackagetool6"] + args + ["--install", staged], timeout=120)
        if proc.returncode != 0:
            if had and not os.path.isdir(WALLPAPER_PKG_DIR):
                shutil.copytree(backup, WALLPAPER_PKG_DIR, symlinks=True)
                return ("the wallpaper plugin did not install (%s) — the previous package "
                        "was put back" % last_line(proc.stderr))
            return "the wallpaper plugin did not install: " + last_line(proc.stderr)
        written.append((WALLPAPER_PKG_DIR, "package"))
        return ""
    finally:
        shutil.rmtree(holding, ignore_errors=True)


def write_shortcuts(src, shell_dir, written):
    scheme = os.path.join(src, "extra", "kde", "shortcuts.conf")
    if not os.path.isfile(scheme):
        return "the clone ships no shortcut scheme"
    parser = configparser.RawConfigParser(strict=False)
    parser.optionxform = str
    try:
        parser.read(scheme, encoding="utf-8")
    except configparser.Error as exc:
        return "the shortcut scheme does not parse: %s" % exc

    def subst(text):
        return text.replace("@SHELL_NAME@", SHELL_NAME).replace("@SHELL_DIR@", shell_dir)

    actions = [(slug, parser[slug].get("Name", slug), subst(parser[slug].get("Exec", "")))
               for slug in sorted(parser.sections())]
    if len(actions) < 2:
        return "the shortcut scheme holds fewer than two actions"
    lines = ["[Desktop Entry]", "Type=Application", "Name=Serpantinum", "Icon=serpantinum",
             "Exec=" + subst("qs -c @SHELL_NAME@ ipc call settings toggle"),
             "StartupNotify=false",
             "Actions=" + "".join(slug + ";" for slug, _, _ in actions)]
    for slug, name, exe in actions:
        lines += ["", "[Desktop Action %s]" % slug, "Name=" + name, "Exec=" + exe]
    body = "\n".join(lines) + "\n"

    for directory, text, mode in ((KGA, "#!/usr/bin/env xdg-open\n" + body, 0o755),
                                  (APPS, body, 0o644)):
        os.makedirs(directory, exist_ok=True)
        path = os.path.join(directory, SHORTCUT_FILE)
        write_file(path, text, mode)
        written.append((path, "shortcut"))

    icon = os.path.join(src, "extra", "kde", "serpantinum.svg")
    if os.path.isfile(icon):
        os.makedirs(ICONS, exist_ok=True)
        dest = os.path.join(ICONS, "serpantinum.svg")
        shutil.copy2(icon, dest)
        os.chmod(dest, 0o644)
        written.append((dest, "shortcut"))
    return ""


def write_file(path, text, mode):
    directory = os.path.dirname(path)
    fd, tmp = tempfile.mkstemp(dir=directory, prefix=".update-")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(text)
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def write_autostart(shell_dir, written):
    os.makedirs(AUTOSTART, exist_ok=True)
    for base, name, exe in AUTOSTART_ENTRIES:
        path = os.path.join(AUTOSTART, base + ".desktop")
        body = ("[Desktop Entry]\nType=Application\nName=%s\nExec=%s\nTerminal=false\n"
                "NoDisplay=true\nX-KDE-autostart-after=plasma-workspace\n"
                "X-GNOME-Autostart-enabled=true\n"
                % (name, exe.replace("@SHELL_DIR@", shell_dir)))
        write_file(path, body, 0o644)
        written.append((path, "autostart"))


def read_text(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            return fh.read()
    except OSError:
        return ""


def write_grants(src, shell_dir, written, notes):
    """Returns True when a grant's contents actually changed: KWin caches the
    verdict per connection, so only then does the shell need a process restart."""
    os.makedirs(APPS, exist_ok=True)
    changed = False
    screencast = os.path.join(src, "extra", SCREENCAST_GRANT)
    if os.path.isfile(screencast):
        dest = os.path.join(APPS, SCREENCAST_GRANT)
        changed = changed or read_text(dest) != read_text(screencast)
        shutil.copy2(screencast, dest)
        os.chmod(dest, 0o644)
        written.append((dest, "desktop"))

    template = os.path.join(src, "extra", KWINSHOT_GRANT)
    binary = os.path.join(shell_dir, "helpers", "kwinshot", "kwinshot")
    target = os.path.join(APPS, KWINSHOT_GRANT)
    if os.access(binary, os.X_OK) and os.path.isfile(template):
        body = read_text(template).replace("@KWINSHOT@", binary)
        changed = changed or read_text(target) != body
        write_file(target, body, 0o644)
        written.append((target, "desktop"))
    else:
        # A grant must not outlive the binary it names, or it is inert and unexplained.
        for name in (KWINSHOT_GRANT, KWINSHOT_GRANT_DEV):
            path = os.path.join(APPS, name)
            if os.path.exists(path):
                changed = True
            try:
                os.remove(path)
            except OSError:
                pass
        notes.append("no kwinshot binary — the ScreenShot2 grant was revoked")

    dev = os.path.join(APPS, KWINSHOT_GRANT_DEV)
    if os.path.isfile(dev):
        exe = next((l.split("=", 1)[1].strip() for l in read_text(dev).splitlines()
                    if l.startswith("Exec=")), "")
        if exe and not os.access(exe, os.X_OK):
            try:
                os.remove(dev)
                changed = True
                notes.append("dropped the dev ScreenShot2 grant: %s is gone" % exe)
            except OSError:
                pass
    return changed


def apply_preflight(man):
    src = str(man.get("srcDir") or "")
    shell_dir = str(man.get("shellDir") or DEFAULT_SHELL_DIR)
    branch = wanted_branch(man)
    installed = str(man.get("commit") or "")

    blocked = update_blocked(src, shell_dir)
    if blocked:
        raise Handled(blocked)
    if local_changes(src):
        raise Handled("the clone at %s has local modifications — a checkout would lose "
                      "them, so nothing was touched" % src)
    target = git(src, "rev-parse", "--verify", "--quiet",
                 "refs/remotes/origin/" + branch, check=False).stdout.strip()
    if not target:
        raise Handled("the clone has no origin/%s yet — run a check first" % branch)
    if not installed:
        raise Handled("the manifest records no installed commit")
    if installed == target:
        raise Handled("already at %s — there is nothing to apply" % target[:7])
    # Only meaningful within one branch. Moving onto another is expected to diverge, and
    # refusing it would make the branch picker useless for the thing it exists for.
    ancestry = git(src, "merge-base", "--is-ancestor", installed, target, check=False)
    if ancestry.returncode != 0 and branch == installed_branch(man):
        raise Handled("%s is not an ancestor of %s — the branch was rewritten; reinstall "
                      "rather than update" % (installed[:7], target[:7]))
    if branch == installed_branch(man):
        ahead_of_target = head_blocked(src, target)
        if ahead_of_target:
            raise Handled(ahead_of_target)
    return src, shell_dir, branch, installed, target


def cmd_apply(_args):
    prog = Progress(APPLY_STEPS)
    notes, needs_logout = [], []
    needs_restart = False
    written = []
    emit({"phase": "start", "done": 0, "total": APPLY_STEPS, "message": "Checking the clone"})

    try:
        man = load_manifest()
        src, shell_dir, branch, installed, target = apply_preflight(man)
        touched = changed_paths(src, installed, target)
        counts = group_counts(touched)
        prog.step("preflight", "%d files changed since %s" % (len(touched), installed[:7]))

        # Detached, never -B: no branch ref moves, so no local commit can be orphaned.
        # A blob:none clone has to fetch every changed blob here, so this needs network.
        git(src, "checkout", "--quiet", "--detach", target, timeout=CHECKOUT_TIMEOUT)
        prog.step("checkout", "Clone checked out at %s (was %s)"
                  % (target[:7], installed[:7]))
    except Handled as exc:
        emit({"final": True, "ok": False, "error": str(exc), "needsLogout": [],
              "logoutReasons": [], "needsRestart": False})
        return None

    # Same directory as the live root, so the swap is one rename on one filesystem.
    # Dotted and short-lived: Quickshell lists every named config dir under this one.
    parent = os.path.dirname(os.path.realpath(shell_dir))
    suffix = "%d-%d" % (os.getpid(), int(time.time()))
    stage = os.path.join(parent, ".%s.stage.%s" % (SHELL_NAME, suffix))
    retired = os.path.join(parent, ".%s.old.%s" % (SHELL_NAME, suffix))
    swapped = False
    stranded = ""
    try:
        stage_tree(src, stage)
        prog.step("stage", "New tree staged beside the live one")

        built = build_binaries(stage, notes)
        prog.step("build", "Compiled %d of 2 helpers" % len(built))

        kept, dropped = preserve_extras(src, shell_dir, stage)
        if kept:
            notes.append("kept %d file(s) of yours: %s"
                         % (len(kept), ", ".join(sorted(kept)[:4])))
        if dropped:
            notes.append("%d file(s) this release no longer ships were not carried over: "
                         "%s — the previous tree is kept under %s/%s/backups"
                         % (len(dropped), ", ".join(sorted(dropped)[:4]),
                            DATA_HOME, SHELL_NAME))

        if swap_dirs(stage, shell_dir):
            retired = stage
        else:
            os.rename(shell_dir, retired)
            try:
                os.rename(stage, shell_dir)
            except OSError as exc:
                try:
                    os.rename(retired, shell_dir)
                except OSError:
                    stranded = retired
                    raise Handled("could not swap the new tree in (%s), and could not put "
                                  "the old one back: your shell tree is still whole at %s "
                                  "— move it to %s by hand. The new tree was left at %s; "
                                  "nothing was deleted" % (exc, retired, shell_dir, stage))
                raise Handled("could not swap the new tree in; nothing was changed")
        swapped = True
        kept_at = retire_to_backups(retired)
        prog.step("swap", "Shell tree replaced" +
                  (", previous one kept at %s" % kept_at if kept_at else ""))

        for rel in BINARY_RELS:
            path = os.path.join(shell_dir, rel)
            if os.path.exists(path):
                written.append((path, "binary"))
        for base, dirs, files in os.walk(shell_dir):
            dirs[:] = [d for d in dirs if d != "__pycache__"]
            for name in files:
                path = os.path.join(base, name)
                if os.path.relpath(path, shell_dir) not in BINARY_RELS:
                    written.append((path, "shell"))

        copied, removed = sync_matugen(src, man, written)
        prog.step("matugen", "%d files synced, %d dropped" % (copied, removed))

        changed = logout_reasons(touched, counts)

        problem = install_tabbox(src, written)
        if problem:
            notes.append(problem)
        elif LOGOUT_TABBOX in changed:
            needs_logout.append(LOGOUT_TABBOX)
        prog.step("tabbox", problem or "Task switcher package installed")

        problem = install_wallpaper(src, written)
        if problem:
            notes.append(problem)
        elif LOGOUT_WALLPAPER in changed:
            needs_logout.append(LOGOUT_WALLPAPER)
        prog.step("wallpaper", problem or "Wallpaper plugin installed")

        problem = write_shortcuts(src, shell_dir, written)
        if problem:
            notes.append(problem)
        elif LOGOUT_SHORTCUTS in changed:
            needs_logout.append(LOGOUT_SHORTCUTS)
        write_autostart(shell_dir, written)
        needs_restart = write_grants(src, shell_dir, written, notes)
        if which("kbuildsycoca6"):
            run(["kbuildsycoca6"], timeout=60)
        prog.step("desktop", "Shortcuts, autostart and grants rewritten")

        record = dict(man)
        record.update({"schema": 1, "commit": target, "branch": branch,
                       "slug": str(man.get("slug") or SLUG), "installedAt": utc_now(),
                       "shellDir": shell_dir, "srcDir": src,
                       "aurHelper": str(man.get("aurHelper") or aur_helper())})
        extras = man.get("extras")
        record["extras"] = [str(x) for x in extras] if isinstance(extras, list) else []
        files = [{"path": p, "kind": k} for p, k in manifest_files(man)
                 if k not in OWNED_KINDS]
        seen = set(entry["path"] for entry in files)
        for path, kind in written:
            if path not in seen:
                files.append({"path": path, "kind": kind})
                seen.add(path)
        record["files"] = files
        write_manifest(record)
        prog.step("manifest", "Recorded %d files at %s" % (len(files), target[:7]))
    except Handled as exc:
        if not stranded:
            shutil.rmtree(stage, ignore_errors=True)
        emit({"final": True, "ok": False, "error": str(exc), "needsLogout": needs_logout,
              "logoutReasons": logout_detail(needs_logout), "needsRestart": needs_restart})
        return None
    except (OSError, shutil.Error) as exc:
        if not swapped and not stranded:
            shutil.rmtree(stage, ignore_errors=True)
        message = "%s at step %d of %d: %s" % (type(exc).__name__, prog.done + 1,
                                               prog.total, exc)
        if stranded:
            message += (" — your shell tree is at %s and the new one at %s; nothing was "
                        "deleted" % (stranded, stage))
        emit({"final": True, "ok": False, "error": message, "needsLogout": needs_logout,
              "logoutReasons": logout_detail(needs_logout), "needsRestart": needs_restart})
        return None

    if notes:
        emit({"phase": "notes", "done": prog.done, "total": prog.total,
              "message": "; ".join(notes)})
    emit({"final": True, "ok": True, "error": "", "needsLogout": needs_logout,
          "logoutReasons": logout_detail(needs_logout), "needsRestart": needs_restart})
    return None


# ── entry point ──────────────────────────────────────────────────────────────
COMMANDS = {"status": cmd_status, "check": cmd_check, "log": cmd_log,
            "plan": cmd_plan, "apply": cmd_apply}


def main():
    global OVERRIDE_BRANCH
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("command", choices=sorted(COMMANDS))
    parser.add_argument("--branch", default="",
                        help="track this branch instead of the installed one")
    parser.add_argument("--json", action="store_true",
                        help="accepted for symmetry; output is always JSON")
    args = parser.parse_args()
    OVERRIDE_BRANCH = re.sub(r"[^A-Za-z0-9._/-]", "", args.branch or "")
    result = COMMANDS[args.command](args)
    if result is not None:
        emit(result)
    return 0


if __name__ == "__main__":
    sys.exit(main())
