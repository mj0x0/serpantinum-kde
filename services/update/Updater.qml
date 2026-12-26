// The Update page's model. Every git call lives in helpers/update.py behind one-shot
// Processes; nothing here reaches the network until check() is called, and the manifest
// install.sh wrote is the only thing that says which tree is the managed one.
pragma Singleton

import "../caching"
import "../settings"
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    Caching { id: paths }

    // --- the surface the Update page and the sidebar badge bind to ----------------

    // "idle"|"checking"|"available"|"uptodate"|"uncomparable"|"applying"|"ready"|"needs_system"
    // |"error"|"detached"
    property string state: "idle"
    property bool updateAvailable: false
    property string installedShort: ""
    property string remoteShort: ""
    // [{ sha, short, subject, date, author }], newest first
    property var commits: []
    property int behind: 0
    // compared is false when the helper could not measure the distance at all; behind is
    // then meaningless and compareError says why.
    property bool compared: false
    property string compareError: ""
    property real progress: 0.0
    // fileCount is what plan says the update writes; the step pair is apply's own phase counter.
    property int fileCount: 0
    property int stepDone: 0
    property int stepTotal: 0
    property string phase: ""
    property string message: ""
    property string notes: ""
    property string fetchError: ""

    // Advanced: track a branch other than the installed one, so an update can be tried
    // before it reaches main. Empty means "whatever the manifest records".
    property string branch: ""
    property string installedBranch: ""
    property bool branchOverridden: false
    property var branches: []
    readonly property string trackedBranch:
        root.branch !== "" ? root.branch : (root.installedBranch !== "" ? root.installedBranch : "main")

    function _branchArgs() {
        var b = ShellSettings.value("update.branch", "");
        return (typeof b === "string" && b !== "") ? ["--branch", b] : [];
    }

    function setBranch(name) {
        var want = (typeof name === "string") ? name.trim() : "";
        if (want === root.installedBranch)
            want = "";
        ShellSettings.setValue("update.branch", want);
        root.branch = want;
        root.commits = [];
        root.behind = 0;
        root.updateAvailable = false;
        root.refresh();
    }
    // detached | helper_exit | helper_unreadable | status_failed | check_failed
    // | log_failed | plan_failed | apply_failed
    property string errorCode: ""
    property string errorMessage: ""
    property var needsLogout: []
    property bool needsRestart: false
    property var missingPackages: []
    property string rootCommand: ""
    property bool checking: false

    readonly property bool badgeVisible: root.updateAvailable && root.state !== "applying"

    function check() {
        if (root.checking || root._busy || root.state === "applying" || root.state === "detached")
            return;
        root._networked = true;
        root.checking = true;
        root.state = "checking";
        root.errorCode = "";
        root.errorMessage = "";
        root._stderr = "";
        checkProc.stale = false;
        checkProc.running = true;
    }

    function apply() {
        if (root.state !== "available" || root._busy)
            return;
        root.errorCode = "";
        root.errorMessage = "";
        root.progress = 0.0;
        root.stepDone = 0;
        root.stepTotal = 0;
        root.phase = "";
        root.needsLogout = [];
        root.needsRestart = false;
        root._applyStderr = "";
        root.state = "applying";
        applyProc.running = true;
    }

    // The page calls this when it opens: the manifest may have been written after the view
    // below was set up, in which case its watch never fired.
    function refresh() {
        // Armed before the guard: a refresh that lands on the construction-time read is
        // dropped, but the read in flight should still be allowed to hand over to a fetch.
        root._autoArmed = true;
        // "ready" outlives a status re-read: the files are on disk but not live, so a
        // re-read would report uptodate and drop the reload/logout notice with it.
        if (root._busy || root.state === "applying" || root.state === "ready")
            return;
        manifestView.reload();
        root._runStatus();
    }

    function dismissError() {
        root.errorCode = "";
        root.errorMessage = "";
        if (root.state === "error")
            root.state = "idle";
    }

    // --- paths --------------------------------------------------------------------

    // shellDir is a file:// URL; a command needs a plain path.
    readonly property string _shellPath: ("" + Quickshell.shellDir).replace(/^file:\/\//, "")
    readonly property string _helper: root._shellPath + "/helpers/update.py"
    readonly property string _stateDir: paths.getStateDir("update")
    readonly property string _manifestPath: root._stateDir + "/manifest.json"

    property string _installedDir: ""
    property bool _manifestPresent: false

    property string _remoteCommit: ""
    property string _installedCommit: ""
    property string _lastFetch: ""
    property string _lastNotifiedKey: ""
    property bool _autoArmed: false
    property bool _autoChecked: false
    property bool _networked: false
    property string _stderr: ""
    property string _applyStderr: ""

    readonly property bool _busy: statusProc.running || checkProc.running
        || logProc.running || planProc.running || applyProc.running

    // Nothing networked here: the badge needs a commit count the last fetch already left
    // in the clone, and asking for one costs a single local git call.
    Component.onCompleted: {
        var b = ShellSettings.value("update.branch", "");
        root.branch = (typeof b === "string") ? b : "";
        manifestView.reload();
        root._runStatus();
    }

    function _str(v) { return (v === undefined || v === null) ? "" : "" + v; }

    // The last line, not the whole stream: a traceback's useful line is its last.
    function _lastLine(text) {
        var lines = ("" + text).split("\n");
        for (var i = lines.length - 1; i >= 0; i--)
            if (lines[i].trim() !== "")
                return lines[i].trim();
        return "";
    }

    function _runStatus() {
        statusProc.stale = false;
        statusProc.running = true;
    }

    // --- ingestion ------------------------------------------------------------------

    function _ingest(text, source) {
        var d;
        try {
            d = JSON.parse(("" + text).trim() || "null");
        } catch (e) {
            root._fail("helper_unreadable", "The update helper returned unreadable output.");
            return;
        }
        if (!d || typeof d !== "object" || Array.isArray(d)) {
            root._fail("helper_unreadable", "The update helper returned unreadable output.");
            return;
        }
        if (d.ok !== true) {
            root._fail(source + "_failed",
                       root._str(d.error) || ("The update helper could not read the " + source + "."));
            return;
        }
        if (source === "log")
            root._applyLog(d);
        else if (source === "plan")
            root._applyPlan(d);
        else
            root._applyStatus(d);
    }

    function _applyStatus(d) {
        root.installedShort = root._str(d.installedShort);
        root.remoteShort = root._str(d.remoteShort);
        root._remoteCommit = root._str(d.remoteCommit);
        root._installedCommit = root._str(d.installedCommit);
        root.behind = Math.max(0, Number(d.behind) || 0);
        root.compared = d.compared === true;
        root.compareError = root._str(d.compareError);
        root.fetchError = root._str(d.fetchError);
        root.installedBranch = root._str(d.installedBranch);
        root.branchOverridden = d.branchOverridden === true;
        root.branches = Array.isArray(d.branches) ? d.branches : [];
        root._lastFetch = root._str(d.lastFetch);
        if (root._str(d.shellDir) !== "")
            root._installedDir = root._str(d.shellDir);
        root.errorCode = "";
        root.errorMessage = "";

        if (d.detached === true) {
            root.state = "detached";
            root.updateAvailable = false;
            root.errorCode = "detached";
            root.errorMessage = root._str(d.detachedReason) || root._detachedExplanation();
            root._settle();
            return;
        }

        if (!root._networked)
            root._armAutoCheck();
        root._advance();
    }

    function _detachedExplanation() {
        var installed = root._installedDir !== "" ? root._installedDir : "the installed copy";
        if (!root._manifestPresent && root._installedDir === "")
            return "This shell was not installed by install.sh, so there is no record of which "
                 + "tree to update. Run the installer once to enable updates.";
        return "This shell is running from " + root._shellPath + ", but the copy the updater "
             + "manages is " + installed + ". Updates stay off until the shell runs from it.";
    }

    function _advance() {
        // On another branch "behind" is the wrong question: a test branch can sit beside the
        // installed commit rather than ahead of it, and still be the thing you want installed.
        const differs = root.branchOverridden
            ? (root._remoteCommit !== "" && root._remoteCommit !== root._installedCommit)
            : root.behind > 0;
        // No comparison is not the same as no difference, and must never read as "up to date".
        if (!root.compared || !differs) {
            root.commits = [];
            root.needsLogout = [];
            root.fileCount = 0;
            root.missingPackages = [];
            root.rootCommand = "";
            root.needsRestart = false;
            root.state = root.compared ? "uptodate" : "uncomparable";
            root.updateAvailable = false;
            root._settle();
            return;
        }
        logProc.stale = false;
        logProc.running = true;
    }

    function _applyLog(d) {
        var raw = Array.isArray(d.commits) ? d.commits : [];
        var out = [];
        for (var i = 0; i < raw.length; i++) {
            var c = raw[i];
            if (!c || typeof c !== "object")
                continue;
            var sha = root._str(c.sha);
            var shortSha = root._str(c.short) || sha.substring(0, 7);
            if (sha === "" && shortSha === "")
                continue;
            out.push({
                sha: sha,
                short: shortSha,
                subject: root._str(c.subject),
                date: root._str(c.date),
                author: root._str(c.author)
            });
        }
        root.commits = out;
        planProc.stale = false;
        planProc.running = true;
    }

    function _applyPlan(d) {
        root.fileCount = Math.max(0, Number(d.fileCount) || 0);
        root.missingPackages = root._strings(d.missingPackages);
        root.needsLogout = root._strings(d.needsLogout);
        root.needsRestart = d.needsRestart === true;
        root.rootCommand = root._str(d.rootCommand);
        // Packages or an AUR helper mean a terminal and a password, which apply() never does.
        root.state = (d.needsRoot === true || root.missingPackages.length > 0)
            ? "needs_system" : "available";
        root.updateAvailable = true;
        root._maybeNotify();
        root._settle();
    }

    function _strings(v) {
        var raw = Array.isArray(v) ? v : [];
        var out = [];
        for (var i = 0; i < raw.length; i++) {
            var s = root._str(raw[i]);
            if (s !== "")
                out.push(s);
        }
        return out;
    }

    function _applyLine(line) {
        var d;
        try {
            d = JSON.parse(("" + line).trim() || "null");
        } catch (e) {
            return;
        }
        if (!d || typeof d !== "object" || Array.isArray(d))
            return;

        if (d.final === true) {
            root.needsLogout = root._strings(d.needsLogout);
            root.needsRestart = d.needsRestart === true;
            if (d.ok === true) {
                root.progress = 1.0;
                root.phase = "";
                root.message = "";
                root.updateAvailable = false;
                root.behind = 0;
                root.state = "ready";
            } else {
                root._fail("apply_failed", root._str(d.error) || "The update could not be applied.");
            }
            return;
        }

        root.phase = root._str(d.phase);
        root.message = root._str(d.message);
        // The notes line is the only carrier for non-fatal failures, and the final line
        // lands straight after it and hides the progress card, so keep it for the result.
        if (root.phase === "notes" && root.message !== "")
            root.notes = root.message;
        var done = Math.max(0, Number(d.done) || 0);
        var total = Math.max(0, Number(d.total) || 0);
        root.stepDone = done;
        root.stepTotal = total;
        root.progress = total > 0 ? Math.max(0.0, Math.min(1.0, done / total)) : 0.0;
    }

    function _fail(code, message) {
        root.errorCode = code;
        root.errorMessage = message;
        root.state = "error";
        root.updateAvailable = false;
        root.phase = "";
        root._settle();
    }

    function _settle() {
        root.checking = false;
        root._networked = false;
    }

    // --- the one automatic check ------------------------------------------------------

    readonly property int _autoCheckAfterMs: 6 * 60 * 60 * 1000

    function _fetchIsStale() {
        if (root._lastFetch === "")
            return true;
        var t = Date.parse(root._lastFetch);
        if (!isFinite(t))
            return true;
        return (Date.now() - t) >= root._autoCheckAfterMs;
    }

    // On unless switched off, once per shell, and only after the page has asked for a refresh.
    function _armAutoCheck() {
        if (root._autoChecked || autoCheckTimer.running || !root._autoArmed)
            return;
        if (ShellSettings.value("update.autoCheck", true) === false)
            return;
        if (!root._fetchIsStale())
            return;
        autoCheckTimer.restart();
    }

    // Deferred: starting the fetch from inside the status run's own stdout handler would be
    // refused as busy, and a refusal would burn the one check this shell gets.
    Timer {
        id: autoCheckTimer
        interval: 500
        onTriggered: {
            root.check();
            if (root.checking)
                root._autoChecked = true;
        }
    }

    // --- notification -------------------------------------------------------------------

    function _saveNotifiedKey(key) {
        root._lastNotifiedKey = key;
        notifiedView.setText(key + "\n");
    }

    // Off by default, and keyed on the commit alone so one release notifies once even
    // after the knob is switched on.
    function _maybeNotify() {
        if (ShellSettings.value("update.notify", false) !== true)
            return;
        if (root.state !== "available" && root.state !== "needs_system")
            return;
        var key = root._remoteCommit !== "" ? root._remoteCommit : root.remoteShort;
        if (key === "" || key === root._lastNotifiedKey)
            return;
        root._saveNotifiedKey(key);

        var body = root.behind === 1 ? "1 commit behind." : (root.behind + " commits behind.");
        if (root.state === "needs_system")
            body += " Finishing it needs a terminal.";
        Quickshell.execDetached(["notify-send",
            "-a", "Quickshell Update",
            "-u", "low",
            "-i", "software-update-available",
            "Update available",
            body + " Open Settings > Update."]);
    }

    // --- files ----------------------------------------------------------------------------

    FileView {
        id: manifestView
        path: root._manifestPath
        watchChanges: true
        printErrors: false
        onFileChanged: manifestView.reload()
        onLoaded: root._applyManifest(manifestView.text())
        onLoadFailed: {
            root._manifestPresent = false;
            root._installedDir = "";
        }
    }

    function _applyManifest(text) {
        var d;
        try {
            d = JSON.parse(("" + text).trim() || "null");
        } catch (e) {
            d = null;
        }
        if (!d || typeof d !== "object" || Array.isArray(d)) {
            root._manifestPresent = false;
            return;
        }
        root._manifestPresent = true;
        if (root._str(d.shellDir) !== "")
            root._installedDir = root._str(d.shellDir);
        var commit = root._str(d.commit);
        if (commit !== "")
            root.installedShort = commit.substring(0, 7);
    }

    // blockLoading reads this synchronously at construction, so the key is in hand before
    // any check can come back and re-notify a version the user already saw.
    FileView {
        id: notifiedView
        path: root._stateDir + "/last-notified"
        blockLoading: true
        atomicWrites: true
        printErrors: false
        Component.onCompleted: root._lastNotifiedKey = ("" + notifiedView.text()).trim()
    }

    // --- helper calls -----------------------------------------------------------------------

    Process {
        id: statusProc
        property bool stale: false      // an abandoned run: its output and its exit are dropped
        command: ["python3", root._helper, "status", "--json"].concat(root._branchArgs())
        stdout: StdioCollector {
            onStreamFinished: if (!statusProc.stale) root._ingest(this.text, "status")
        }
        stderr: StdioCollector {
            onStreamFinished: root._stderr = root._lastLine(this.text)
        }
        onExited: (code, status) => {
            if (statusProc.stale)
                return;
            if (code !== 0)
                root._fail("helper_exit", root._stderr || ("The update helper exited with code " + code + "."));
        }
    }

    Process {
        id: checkProc
        property bool stale: false
        command: ["python3", root._helper, "check", "--json"].concat(root._branchArgs())
        stdout: StdioCollector {
            onStreamFinished: if (!checkProc.stale) root._ingest(this.text, "check")
        }
        stderr: StdioCollector {
            onStreamFinished: root._stderr = root._lastLine(this.text)
        }
        onExited: (code, status) => {
            if (checkProc.stale)
                return;
            if (code !== 0)
                root._fail("helper_exit", root._stderr || ("The update helper exited with code " + code + "."));
        }
    }

    Process {
        id: logProc
        property bool stale: false
        command: ["python3", root._helper, "log", "--json"].concat(root._branchArgs())
        stdout: StdioCollector {
            onStreamFinished: if (!logProc.stale) root._ingest(this.text, "log")
        }
        stderr: StdioCollector {
            onStreamFinished: root._stderr = root._lastLine(this.text)
        }
        onExited: (code, status) => {
            if (logProc.stale)
                return;
            if (code !== 0)
                root._fail("helper_exit", root._stderr || ("The update helper exited with code " + code + "."));
        }
    }

    Process {
        id: planProc
        property bool stale: false
        command: ["python3", root._helper, "plan", "--json"].concat(root._branchArgs())
        stdout: StdioCollector {
            onStreamFinished: if (!planProc.stale) root._ingest(this.text, "plan")
        }
        stderr: StdioCollector {
            onStreamFinished: root._stderr = root._lastLine(this.text)
        }
        onExited: (code, status) => {
            if (planProc.stale)
                return;
            if (code !== 0)
                root._fail("helper_exit", root._stderr || ("The update helper exited with code " + code + "."));
        }
    }

    Process {
        id: applyProc
        command: ["python3", root._helper, "apply"].concat(root._branchArgs())
        stdout: SplitParser {
            onRead: function (line) { root._applyLine(line); }
        }
        stderr: StdioCollector {
            onStreamFinished: root._applyStderr = root._lastLine(this.text)
        }
        onExited: (code, status) => {
            // The terminal line settles the state; reaching here still in "applying" means
            // the helper died without writing one.
            if (root.state !== "applying")
                return;
            root._fail("apply_failed",
                       root._applyStderr || ("The update helper exited with code " + code + "."));
        }
    }
}
