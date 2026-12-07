// Every live surface's shape, per screen. AttachedSurface publishes into it and reads its
// neighbours back, so a card and the bar it hangs off are drawn as one union with fillets.
// Ported from serpantinum v2 SurfaceRegistry.qml; the bar's facts stay in BarState.
pragma Singleton

import QtQuick
import Quickshell

Singleton {
    id: root

    property var shapes: ({})
    property int revision: 0
    signal screenShapesChanged(string screenName, string kind)

    function arraysEqual(a, b) {
        if (a === b) return true;
        if (!Array.isArray(a) || !Array.isArray(b)) return false;
        if (a.length !== b.length) return false;
        for (let i = 0; i < a.length; i++) {
            if (a[i] !== b[i]) return false;
        }
        return true;
    }

    function shapesEqual(a, b) {
        if (a === b) return true;
        if (!a || !b || typeof a !== "object" || typeof b !== "object") return false;
        if (a.kind !== b.kind || a.x !== b.x || a.y !== b.y || a.w !== b.w || a.h !== b.h || a.smoothing !== b.smoothing) return false;
        if (!arraysEqual(a.r, b.r)) return false;
        if (!arraysEqual(a.attachTo, b.attachTo)) return false;
        return true;
    }

    function publishShape(screenName, id, shape) {
        if (!screenName || !id) return;
        const bucket = root.shapes[screenName];
        const cur = bucket ? bucket[id] : undefined;
        if (cur !== undefined && shapesEqual(cur, shape)) return;
        const next = Object.assign({}, root.shapes);
        next[screenName] = Object.assign({}, bucket || {});
        next[screenName][id] = shape;
        root.shapes = next;
        root.revision++;
        root.screenShapesChanged(screenName, shape && shape.kind ? String(shape.kind) : "");
    }

    function withdrawShape(screenName, id) {
        if (!screenName || !id) return;
        const bucket = root.shapes[screenName];
        if (!bucket || bucket[id] === undefined) return;
        const oldKind = (bucket[id] && bucket[id].kind) ? String(bucket[id].kind) : "";
        const next = Object.assign({}, root.shapes);
        next[screenName] = Object.assign({}, bucket);
        delete next[screenName][id];
        root.shapes = next;
        root.revision++;
        root.screenShapesChanged(screenName, oldKind);
    }

    function shapesOn(screenName) {
        if (!screenName) return ({});
        return root.shapes[screenName] || ({});
    }

    // Screen-space origin of a PanelWindow, from its anchors and margins.
    function windowOrigin(win, scr) {
        if (!win || !scr || !win.anchors) return Qt.point(0, 0);
        const a = win.anchors;
        const m = win.margins;
        const wx = a.left ? m.left : (a.right ? (scr.width - win.width - m.right) : ((scr.width - win.width) * 0.5));
        const wy = a.top ? m.top : (a.bottom ? (scr.height - win.height - m.bottom) : ((scr.height - win.height) * 0.5));
        return Qt.point(wx, wy);
    }

    // Along-bar placement: pulled inside a solid bar's span when it fits with a fillet at each
    // end; snapped flush to a bar end it already nearly reaches; otherwise only clamped to the screen.
    function fitToBar(pos, size, spanStart, spanEnd, screenSize, edgeMargin, barEndRadius, cornerRadius, isSolid) {
        const margin = edgeMargin !== undefined ? edgeMargin : 0;
        const lo = margin;
        const hi = Math.max(lo, screenSize - size - margin);
        const solid = isSolid !== undefined ? Boolean(isSolid) : true;
        const hasSpan = spanEnd > spanStart;
        const endR = barEndRadius !== undefined ? barEndRadius : 0;
        const cornerR = cornerRadius !== undefined ? cornerRadius : 0;
        const inset = endR + cornerR;
        if (solid && hasSpan && cornerR > 0.5 && size <= (spanEnd - spanStart - 2 * inset)) {
            return Math.max(spanStart + inset, Math.min(spanEnd - inset - size, pos));
        }
        if (!solid || !hasSpan) return Math.max(lo, Math.min(hi, pos));
        let p = pos;
        if (p + size > spanEnd - endR && p + size < spanEnd) p = spanEnd - size;
        if (p > spanStart && p < spanStart + endR) p = spanStart;
        return Math.max(lo, Math.min(hi, p));
    }

    // A rounded rect scaled about an origin, as a surface shape. radii: [tl, tr, br, bl].
    function surfaceRect(x, y, w, h, scaleX, scaleY, originX, originY, radii) {
        const sx = scaleX !== undefined ? scaleX : 1;
        const sy = scaleY !== undefined ? scaleY : sx;
        const ox = originX !== undefined ? originX : (w * 0.5);
        const oy = originY !== undefined ? originY : (h * 0.5);
        const rs = (sx + sy) * 0.5;
        const r = Array.isArray(radii) && radii.length === 4
            ? [radii[0] * rs, radii[1] * rs, radii[2] * rs, radii[3] * rs]
            : [0, 0, 0, 0];
        return { x: x + ox * (1 - sx), y: y + oy * (1 - sy), w: w * sx, h: h * sy, r: r };
    }

    function itemSurfaceRect(item, box) {
        if (!item) return { x: 0, y: 0, w: 0, h: 0, r: [0, 0, 0, 0] };
        const sc = item.scale;
        let ox = item.width * 0.5;
        let oy = item.height * 0.5;
        const o = item.transformOrigin;
        if (o === Item.Top || o === Item.TopLeft || o === Item.TopRight) oy = 0;
        else if (o === Item.Bottom || o === Item.BottomLeft || o === Item.BottomRight) oy = item.height;
        if (o === Item.Left || o === Item.TopLeft || o === Item.BottomLeft) ox = 0;
        else if (o === Item.Right || o === Item.TopRight || o === Item.BottomRight) ox = item.width;
        const radii = box
            ? [box.topLeftRadius || 0, box.topRightRadius || 0, box.bottomRightRadius || 0, box.bottomLeftRadius || 0]
            : [0, 0, 0, 0];
        return surfaceRect(item.x, item.y, item.width, item.height, sc, sc, ox, oy, radii);
    }
}
