// OmniWM-style edge arrows for Isotope's scrolling engine: hover a side edge
// to reveal a chevron pill, click to focus the next column in that direction.
import "../../services/settings"
import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    readonly property bool enabled: ShellSettings.value("scrollarrows.enabled", true) !== false
    readonly property string home: Quickshell.env("HOME")

    // Current desktop: the same ws-bridge JSON the bar's workspace pills read.
    property int currentDesktop: 1
    FileView {
        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/quickshell/workspaces/workspaces.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                let arr = JSON.parse(text());
                for (let i = 0; i < arr.length; i++)
                    if (arr[i].state === "active") { root.currentDesktop = arr[i].id; return; }
            } catch (e) {}
        }
    }

    // Engine layers, resolved exactly like Isotope: rules-file [desktops] name,
    // then number; kwinrc EngineForDesktops name, then number; then DefaultEngine.
    property var fileByName: ({})
    property var fileByNumber: ({})
    FileView {
        path: root.home + "/.config/poloniumrulesrc"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.parseRules(text())
        onLoadFailed: { root.fileByName = ({}); root.fileByNumber = ({}); }
    }

    property var kwinByName: ({})
    property var kwinByNumber: ({})
    property var desktopNames: ({})
    property string defaultEngine: "0"
    FileView {
        path: root.home + "/.config/kwinrc"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.parseKwinrc(text())
        onLoadFailed: {
            root.kwinByName = ({}); root.kwinByNumber = ({});
            root.desktopNames = ({}); root.defaultEngine = "0";
        }
    }

    function parseRules(text) {
        let byName = {}, byNumber = {};
        let lines = ("" + text).split("\n");
        let inDesktops = false;
        for (let i = 0; i < lines.length; i++) {
            let line = lines[i].trim();
            if (line === "" || line[0] === "#" || line[0] === ";") continue;
            if (line[0] === "[") { inDesktops = line.toLowerCase() === "[desktops]"; continue; }
            if (!inDesktops) continue;
            let eq = line.indexOf("=");
            if (eq < 1) continue;
            let key = line.slice(0, eq).trim();
            let val = line.slice(eq + 1).trim();
            if (/^\d+$/.test(key)) byNumber[parseInt(key)] = val;
            else byName[key.toLowerCase()] = val;
        }
        fileByName = byName;
        fileByNumber = byNumber;
    }

    function parseKwinrc(text) {
        let byName = {}, byNumber = {}, names = {};
        let engines = "", defEngine = "0";
        let lines = ("" + text).split("\n");
        let group = "";
        for (let i = 0; i < lines.length; i++) {
            let line = lines[i].trim();
            if (line === "" || line[0] === "#") continue;
            if (line[0] === "[") { group = line.toLowerCase(); continue; }
            let eq = line.indexOf("=");
            if (eq < 1) continue;
            let key = line.slice(0, eq).trim();
            let val = line.slice(eq + 1).trim();
            if (group === "[script-polonium]") {
                if (key === "EngineForDesktops") engines = val;
                else if (key === "DefaultEngine") defEngine = val;
            } else if (group === "[desktops]") {
                let m = key.match(/^Name_(\d+)$/);
                if (m) names[parseInt(m[1])] = val;
            }
        }
        // Same split as Isotope: lastIndexOf(":"), so names may carry colons.
        let tokens = engines.split(",");
        for (let t = 0; t < tokens.length; t++) {
            let sep = tokens[t].lastIndexOf(":");
            if (sep === -1) continue;
            let k = tokens[t].slice(0, sep).trim();
            let v = tokens[t].slice(sep + 1).trim();
            if (k === "") continue;
            if (/^\d+$/.test(k)) byNumber[parseInt(k)] = v;
            else byName[k.toLowerCase()] = v;
        }
        kwinByName = byName;
        kwinByNumber = byNumber;
        desktopNames = names;
        defaultEngine = defEngine;
    }

    function isScrolling(v) {
        let s = ("" + v).trim().toLowerCase();
        return s === "scrolling" || s === "6";
    }

    readonly property string currentName: desktopNames[currentDesktop] !== undefined
                                        ? "" + desktopNames[currentDesktop]
                                        : "Desktop " + currentDesktop
    readonly property bool scrollingNow: {
        let nm = currentName.trim().toLowerCase();
        let v = fileByName[nm];
        if (v === undefined) v = fileByNumber[currentDesktop];
        if (v === undefined) v = kwinByName[nm];
        if (v === undefined) v = kwinByNumber[currentDesktop];
        if (v === undefined) v = defaultEngine;
        return isScrolling(v);
    }

    ScrollArrowEdge { isLeft: true;  active: root.enabled && root.scrollingNow }
    ScrollArrowEdge { isLeft: false; active: root.enabled && root.scrollingNow }
}
