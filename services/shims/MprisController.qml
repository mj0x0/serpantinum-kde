// Shim, not a port: upstream's member names over the rice's one MPRIS resolution
// (Lyrics.player). artUrl is the raw MPRIS art, upstream's art_fetch.sh cache does not exist here.
pragma Singleton

import "../lyrics"
import QtQuick
import Quickshell
import Quickshell.Services.Mpris

Singleton {
    id: root

    readonly property MprisPlayer activePlayer: Lyrics.player

    // ---- player selection -------------------------------------------------
    // playerctld proxies whatever is active and no-ops on plasma-browser-integration;
    // both helpers already drop it with --ignore-player, so the lists must agree.
    function isIgnoredPlayer(p) {
        if (!p)
            return true;
        const bus = "" + (p.dbusName || "");
        return bus === "org.mpris.MediaPlayer2.playerctld" || bus.startsWith("org.mpris.MediaPlayer2.playerctld.");
    }

    function playerctlName(p) {
        return p ? ("" + p.dbusName).replace("org.mpris.MediaPlayer2.", "") : "";
    }

    readonly property var players: {
        const vals = Mpris.players ? Mpris.players.values : [];
        const list = [];
        for (let i = 0; i < vals.length; i++)
            if (!root.isIgnoredPlayer(vals[i]))
                list.push(vals[i]);
        return list;
    }
    readonly property var playerList: root.players

    readonly property var playerOptions: {
        const list = root.players;
        const counts = {};
        for (let i = 0; i < list.length; i++) {
            const b = list[i].identity || list[i].desktopEntry || ("Player " + (i + 1));
            counts[b] = (counts[b] || 0) + 1;
        }
        const names = [], seen = {};
        for (let i = 0; i < list.length; i++) {
            const p = list[i];
            const base = p.identity || p.desktopEntry || ("Player " + (i + 1));
            let label = (counts[base] > 1 && p.trackTitle) ? base + " (" + p.trackTitle + ")" : base;
            // Dropdown resolves a pick with indexOf on the label, so equal labels must not survive.
            if (seen[label])
                label += " [" + root.playerctlName(p) + "]";
            if (seen[label])
                label += " " + (i + 1);
            seen[label] = true;
            names.push(label);
        }
        return names;
    }

    // "" follows the automatic resolution; otherwise the playerctl name the user picked.
    property string manualPlayerName: ""
    readonly property bool hasManualPlayer: root.manualPlayerName !== ""
    onManualPlayerNameChanged: Lyrics.playerName = root.manualPlayerName

    // A pick whose bus is gone would silently re-win once that player came back.
    onPlayersChanged: {
        if (root.manualPlayerName === "")
            return;
        const list = root.players;
        for (let i = 0; i < list.length; i++)
            if (root.playerctlName(list[i]) === root.manualPlayerName)
                return;
        root.manualPlayerName = "";
    }

    readonly property int currentPlayerIndex: {
        const target = root.activePlayer;
        const list = root.players;
        if (target)
            for (let i = 0; i < list.length; i++)
                if (list[i] === target)
                    return i;
        return 0;
    }

    function selectPlayerByIndex(idx) {
        const list = root.players;
        if (idx >= 0 && idx < list.length)
            root.manualPlayerName = root.playerctlName(list[idx]);
    }

    function clearPlayerSelection() {
        root.manualPlayerName = "";
    }

    readonly property string activePlayerId: activePlayer ? (activePlayer.dbusName || activePlayer.identity || "") : ""
    readonly property bool hasActivePlayer: activePlayer !== null
    readonly property bool isPlaying: activePlayer ? activePlayer.isPlaying : false
    readonly property string trackTitle: activePlayer ? (activePlayer.trackTitle || "") : ""
    readonly property string trackArtist: activePlayer ? (activePlayer.trackArtist || "") : ""
    readonly property string currentArtUrl: {
        if (!activePlayer) return "";
        if (activePlayer.trackArtUrl && activePlayer.trackArtUrl !== "") return activePlayer.trackArtUrl;
        if (activePlayer.metadata) {
            let m = activePlayer.metadata;
            if (m["mpris:artUrl"]) return m["mpris:artUrl"];
            if (m["artUrl"]) return m["artUrl"];
            if (m["xesam:url"] && typeof m["xesam:url"] === "string" && (m["xesam:url"].startsWith("http") || m["xesam:url"].startsWith("file://"))) {
                if (m["xesam:url"].match(/\.(jpg|jpeg|png|webp)$/i)) return m["xesam:url"];
            }
        }
        return "";
    }
    property real livePosition: activePlayer ? activePlayer.position : 0

    readonly property string artUrl: currentArtUrl

    onActivePlayerChanged: {
        if (root.activePlayer) {
            root.livePosition = root.activePlayer.position;
        }
    }

    Timer {
        interval: 1000
        repeat: true
        running: root.hasActivePlayer && root.isPlaying
        onTriggered: {
            if (root.activePlayer) {
                root.activePlayer.positionChanged();
                root.livePosition = root.activePlayer.position;
            }
        }
    }

    Connections {
        target: root.activePlayer
        function onPositionChanged() {
            if (root.activePlayer) root.livePosition = root.activePlayer.position;
        }
        function onPostTrackChanged() {
            if (root.activePlayer) root.livePosition = root.activePlayer.position;
        }
    }
}
