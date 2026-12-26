// One window for every popup, serpantinum v2's Main.qml on our modules: a clipped box
// morphs between the registry's per-widget geometry while the content is swapped
// inside it. Popups are built on open and torn down after close, so nothing idles.

import "../../services/bar"
import "../../services/layout"
import "../../services/reusables"
import "../../services/settings"
import "../../services/theme"
import "../bluetooth"
import "../music"
import "../network"
import "../notifcenter"
import "../power"
import "../volume"
import QtQuick
import Quickshell
import Quickshell.Wayland
import "../../services/layout/PopupRegistry.js" as Registry

PanelWindow {
    id: host

    readonly property bool shown: Popups.current !== "hidden"
    // On a solid, fill or notched bar the attach-able cards hang off its face and the field joins
    // them to it (cardSurface); a notched bar also stretches an island over them. attachedLook
    // outlives the exit fade so the square corners and fillets leave with the card, not before it.
    property bool attachedLook: false
    property bool flatStart: true
    property bool flatEnd: true
    readonly property bool attachedNow: shown && attachedLook
    // Stays mapped until the exit fade has run out.
    visible: shown || stage.opacity > 0.01
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayershell.Overlay
    WlrLayershell.namespace: "quickshell-popups"
    WlrLayershell.keyboardFocus: !shown ? WlrKeyboardFocus.None
        : passThroughFor(Popups.current) ? WlrKeyboardFocus.OnDemand
        : WlrKeyboardFocus.Exclusive
    color: "transparent"

    // Click-away on: the window spans the screen (minus the bar's strip) so a click anywhere
    // outside dismisses the card. Off: an ondemand card takes only its own pixels, so the
    // window under it keeps scrolling and clicking and only Escape closes the card.
    readonly property bool closeOnClickAway: ShellSettings.value("ui.closeOnClickAway", false) === true
    function passThroughFor(name) {
        return !host.closeOnClickAway && Registry.focusOf(name) === "ondemand";
    }
    readonly property bool passThrough: shown && passThroughFor(Popups.current)

    Region {
        id: cardOnly
        item: box
    }
    Region {
        id: screenWide
        item: barHole
        intersection: Intersection.Xor
        Region { item: box; intersection: Intersection.Subtract }
    }
    mask: host.passThrough ? cardOnly : screenWide

    Scaler { id: scaler; currentWidth: Screen.width; currentHeight: Screen.height }
    function s(v) { return scaler.s(v); }
    MatugenColors { id: mocha }

    Connections {
        target: Popups
        function onRequested(name, arg) { host.switchWidget(name, arg) }
    }

    // The only Escape in this window; a popup may consume it first via handleEscape().
    Shortcut {
        sequence: "Escape"
        enabled: host.shown
        onActivated: {
            var it = stage.item;
            if (it && typeof it.handleEscape === "function" && it.handleEscape()) return;
            Popups.hide();
        }
    }

    MouseArea { anchors.fill: parent; enabled: host.shown; onClicked: Popups.hide() }

    Item {
        id: barHole
        readonly property bool active: host.shown && !BarState.hidden
        readonly property real t: BarState.bandThickness
        x: (active && BarState.position === "right") ? host.width - t : 0
        y: (active && BarState.position === "bottom") ? host.height - t : 0
        width: !active ? 0 : (BarState.isVertical ? t : host.width)
        height: !active ? 0 : (BarState.isVertical ? host.height : t)
    }

    // --- geometry -----------------------------------------------------------
    function iconCenter(name) {
        switch (name) {
        case "network":     return [NetworkState.iconCenterX, NetworkState.iconCenterY];
        case "bluetooth":   return [BluetoothState.iconCenterX, BluetoothState.iconCenterY];
        case "power":       return [PowerState.iconCenterX, PowerState.iconCenterY];
        case "volume":      return [VolumeState.iconCenterX, VolumeState.iconCenterY];
        case "music":       return [MusicState.iconCenterX, MusicState.iconCenterY];
        case "notifcenter": return [NotifCenterState.iconCenterX, NotifCenterState.iconCenterY];
        }
        return [-1, -1];
    }

    function layoutFor(name, item) {
        var t = Registry.get(name);
        if (!t) return null;
        var W = host.width, H = host.height;
        var w = t.w === "fill" ? W : s(t.w);
        var h = t.h === "fill" ? H : s(t.h);
        if (item) {
            if (typeof item.targetMasterWidth === "number" && item.targetMasterWidth >= 50) w = item.targetMasterWidth;
            if (typeof item.targetMasterHeight === "number" && item.targetMasterHeight >= 50) h = item.targetMasterHeight;
        }
        var attached = BarState.solid && !BarState.hidden && Registry.attaches(name);
        var gaps = { top: BarState.topGap, bottom: BarState.bottomGap, left: BarState.leftGap, right: BarState.rightGap };
        if (attached) gaps[BarState.position] = BarState.slabThickness;
        var p = Registry.place(t.pos[BarState.position] || t.pos.top, BarState.position,
                               w, h, W, H, gaps, iconCenter(name), s);
        var fs = attached, fe = attached;
        if (attached && !BarState.notched) {
            // Upstream's fitToBar: inside the slab's span when it fits with a fillet at each end,
            // else left where it is. A corner that lands on the slab goes square, one past its end stays round.
            var vert = BarState.isVertical;
            var pos = vert ? p.y : p.x, size = vert ? h : w;
            pos = Math.round(SurfaceRegistry.fitToBar(pos, size, BarState.spanStart, BarState.spanEnd, vert ? H : W, 12, BarState.endRadius, cornerRadiusOf(item), true));
            if (vert) p.y = pos; else p.x = pos;
            fs = pos >= BarState.spanStart - 0.5 && pos <= BarState.spanEnd + 0.5;
            fe = pos + size >= BarState.spanStart - 0.5 && pos + size <= BarState.spanEnd + 0.5;
        }
        return { x: p.x, y: p.y, w: w, h: h, attached: attached, flatStart: fs, flatEnd: fe };
    }

    function cornerRadiusOf(item) {
        return item && typeof item.attachRadius === "number" && item.attachRadius >= 0 ? item.attachRadius : s(20);
    }

    // Re-evaluated when the screen, the bar or the popup's own target size changes.
    // objectName gates the moment between swapping the item and updating current.
    readonly property var lay: (shown && stage.item && stage.item.objectName === Popups.current)
                               ? layoutFor(Popups.current, stage.item) : null
    onLayChanged: if (lay) applyLayout(lay)

    property real boxX: 0
    property real boxY: 0
    property real boxW: 1
    property real boxH: 1
    property real stageW: 1
    property real stageH: 1

    function applyLayout(l) {
        boxX = l.x; boxY = l.y; boxW = l.w; boxH = l.h;
        stageW = l.w; stageH = l.h;
        attachedLook = l.attached; flatStart = l.flatStart; flatEnd = l.flatEnd;
    }

    // Target geometry, not the animated box, so the island and the box animate in lockstep.
    Binding { target: BarState; property: "attachStart"; value: host.attachedNow ? (BarState.isVertical ? host.boxY : host.boxX) : -1 }
    Binding { target: BarState; property: "attachEnd";   value: host.attachedNow ? (BarState.isVertical ? host.boxY + host.boxH : host.boxX + host.boxW) : -1 }

    // --- switching ----------------------------------------------------------
    property int generation: 0
    property bool morph: false
    property int morphMs: 300
    readonly property int switchMs: 300
    readonly property int exitMs: 180
    property int exitFadeMs: 140
    property bool exitScales: true
    property var components: ({})

    function componentFor(name, url) {
        var c = components[name];
        if (!c) { c = Qt.createComponent(url); components[name] = c; }
        return c;
    }

    function switchWidget(name, arg) {
        generation++;
        var gen = generation;
        clearTimer.stop();

        if (name === "hidden") {
            if (Popups.current !== "hidden") {
                // A popup with beginClose() plays its own outro and says how long it needs.
                var it = stage.item;
                var ms = 0;
                if (it && typeof it.beginClose === "function") {
                    var r = it.beginClose();
                    ms = (typeof r === "number" && r > 0) ? Math.round(r) : 0;
                }
                exitFadeMs = ms > 0 ? ms : 140;
                exitScales = ms === 0;
                clearTimer.interval = ms > 0 ? ms + 40 : 200;
                Popups.current = "hidden";
                Popups.arg = "";
                morphMs = exitMs;
                morph = false;
                clearTimer.gen = gen;
                clearTimer.restart();
            }
            return;
        }

        var t = Registry.get(name);
        if (!t) { console.warn("PopupHost: unknown popup", name); return; }
        var comp = componentFor(name, t.comp);
        // Never cache a failed build: the file is not hot-reload watched, so a fix must retry.
        if (comp.status === Component.Error) { console.warn("PopupHost:", name, comp.errorString()); delete components[name]; return; }
        var item = comp.createObject(stage, {});
        if (!item) { console.warn("PopupHost: could not build", name); return; }
        if (gen !== generation) { item.destroy(); return; }

        var fromHidden = Popups.current === "hidden" || stage.item === null;
        // From hidden the box must not slide over from the last popup's place. A popup that
        // animates itself (an edge sheet) never gets the box stretched into or out of it.
        var selfAnim = item.selfAnimates === true || (stage.item !== null && stage.item.selfAnimates === true);
        morph = !fromHidden && !selfAnim;
        morphMs = switchMs;

        item.objectName = name;
        item.width = Qt.binding(function () { return stage.width; });
        item.height = Qt.binding(function () { return stage.height; });
        if (item.attachEdge !== undefined) item.attachEdge = Qt.binding(function () { return host.attachedLook && stage.item === item ? BarState.position : ""; });
        if (item.attachFlatStart !== undefined) item.attachFlatStart = Qt.binding(function () { return host.flatStart; });
        if (item.attachFlatEnd !== undefined) item.attachFlatEnd = Qt.binding(function () { return host.flatEnd; });
        if (item.closeRequested !== undefined) item.closeRequested.connect(function () { Popups.hideIf(name); });

        var old = stage.item;
        stage.item = item;
        Popups.current = name;
        Popups.arg = arg;
        if (old) old.destroy();
        // An ondemand card is handed the keyboard by a click, not by opening: grabbing it
        // here would undo the layer-shell policy the registry asked for.
        if (!passThroughFor(name))
            item.forceActiveFocus();

        if (fromHidden && !selfAnim) Qt.callLater(function () {
            if (gen === generation && Popups.current === name) morph = true;
        });
    }

    // After the exit fade the popup is torn down; the next open starts clean.
    Timer {
        id: clearTimer
        interval: 200
        property int gen: -1
        onTriggered: {
            if (Popups.current !== "hidden" || gen !== host.generation) return;
            if (stage.item) { stage.item.destroy(); stage.item = null; }
            host.morph = false;
            host.attachedLook = false;
        }
    }

    // The card's body as a surface field, riding the box's live geometry and the stage's scale
    // and fade: on a bar it attaches to, the field joins the two with fillets and squares the
    // corners that rest on the slab (services/reusables/AttachedSurface.qml). The cards' own
    // chassis rectangles are transparent and only mask their content.
    // Frost behind whichever body is painted: the field's for a fielded card, else the
    // sheet's own chassis rect. Both collapse on hide, so no region is stranded.
    readonly property var sheetBlur: (host.visible && !cardSurface.fielded && stage.item
                                      && stage.item.blurRect !== undefined) ? stage.item.blurRect : null
    BackgroundEffect.blurRegion: Blur.enabled && (cardSurface.blurRects.length > 0 || sheetBlur) ? bodyBlur : null
    SurfaceBlur {
        id: bodyBlur
        surface: cardSurface
        Region {
            intersection: Intersection.Combine
            x: host.sheetBlur ? Math.round(box.x + stage.x + host.sheetBlur.x) : 0
            y: host.sheetBlur ? Math.round(box.y + stage.y + host.sheetBlur.y) : 0
            width: host.sheetBlur ? Math.round(host.sheetBlur.width) : 0
            height: host.sheetBlur ? Math.round(host.sheetBlur.height) : 0
            radius: (host.sheetBlur && stage.item && stage.item.blurRadius !== undefined)
                    ? Math.round(stage.item.blurRadius) : 0
        }
    }

    AttachedSurface {
        id: cardSurface
        kind: "popup"
        z: -1
        readonly property real cr: host.cornerRadiusOf(stage.item)
        // Only cards that opted in (attachRadius) hand their body to the field; the sheets and
        // centred popups keep painting their own chassis.
        readonly property bool fielded: stage.item !== null && stage.item.attachRadius !== undefined
        visible: host.visible && fielded && box.width > 0 && box.height > 0
        opacity: stage.opacity
        // A card that declares backgroundColor keeps it; the field applies ui.opacity.
        color: stage.item && stage.item.backgroundColor !== undefined ? stage.item.backgroundColor : mocha.base
        filletRadius: host.attachedLook && BarState.notched ? BarState.fillet : cr
        attachTo: host.attachedLook && fielded ? ["bar"] : []
        publishShape: host.attachedLook && fielded
        rects: {
            var e = host.attachedLook ? BarState.position : "", fs = host.flatStart, fe = host.flatEnd, r = cr;
            var tl = ((e === "top" || e === "left") && fs) ? 0 : r;
            var tr = ((e === "top" && fe) || (e === "right" && fs)) ? 0 : r;
            var bl = ((e === "bottom" && fs) || (e === "left" && fe)) ? 0 : r;
            var br = ((e === "bottom" || e === "right") && fe) ? 0 : r;
            var o = stage.transformOrigin, ox = box.width / 2, oy = box.height / 2;
            if (o === Item.Top) oy = 0; else if (o === Item.Bottom) oy = box.height;
            if (o === Item.Left) ox = 0; else if (o === Item.Right) ox = box.width;
            return [SurfaceRegistry.surfaceRect(box.x, box.y, box.width, box.height, stage.scale, stage.scale, ox, oy, [tl, tr, br, bl])];
        }
    }

    // --- the box that morphs ------------------------------------------------
    Item {
        id: box
        x: host.boxX
        y: host.boxY
        width: host.boxW
        height: host.boxH
        clip: true

        Behavior on x      { enabled: host.morph; NumberAnimation { duration: host.morphMs; easing.type: Easing.OutCubic } }
        Behavior on y      { enabled: host.morph; NumberAnimation { duration: host.morphMs; easing.type: Easing.OutCubic } }
        Behavior on width  { enabled: host.morph; NumberAnimation { duration: host.morphMs; easing.type: Easing.OutCubic } }
        Behavior on height { enabled: host.morph; NumberAnimation { duration: host.morphMs; easing.type: Easing.OutCubic } }

        // Laid out at the target size and centred, so the content never reflows mid-morph.
        Item {
            id: stage
            property Item item: null
            width: host.stageW
            height: host.stageH
            x: (box.width - width) / 2
            y: (box.height - height) / 2
            // Attached cards grow out of the bar instead of their centre.
            transformOrigin: host.attachedLook ? (BarState.position === "top" ? Item.Top : BarState.position === "bottom" ? Item.Bottom : BarState.position === "left" ? Item.Left : Item.Right) : Item.Center
            // Set by popups that play their own entrance and exit; the host then only shows and hides them.
            readonly property bool selfAnimates: item !== null && item.selfAnimates === true

            scale: host.shown || !host.exitScales || selfAnimates ? 1 : 0.96
            Behavior on scale {
                id: scaleBehavior
                enabled: !stage.selfAnimates
                NumberAnimation {
                    readonly property bool opening: scaleBehavior.targetValue > 0.98
                    duration: opening ? 280 : 160
                    easing.type: opening ? Easing.OutCubic : Easing.InCubic
                }
            }
            opacity: host.shown || selfAnimates ? 1 : 0
            Behavior on opacity {
                id: fadeBehavior
                enabled: !stage.selfAnimates
                NumberAnimation {
                    duration: fadeBehavior.targetValue > 0.5 ? 200 : host.exitFadeMs
                    easing.type: fadeBehavior.targetValue > 0.5 ? Easing.OutCubic : Easing.InCubic
                }
            }

            // Swallow clicks on the card so they never reach the catcher above.
            MouseArea { anchors.fill: parent }
        }
    }
}
