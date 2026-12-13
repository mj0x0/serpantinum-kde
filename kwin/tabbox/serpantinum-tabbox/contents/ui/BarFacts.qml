// Where the shell's bar sits, validated here so the layout only asks whether it may attach.
import QtQuick

QtObject {
    id: root

    // tabBox.screenGeometry: the raw output rect, and the only way we can name our screen.
    property rect geo

    property var store: load()

    function load() {
        const c = Qt.createComponent("BarStore.qml", Component.PreferSynchronous);
        return c.status === Component.Ready ? c.createObject(root) : null;
    }

    // QSettings hands every present value back as a string, "0" included.
    function str(key, fallback) {
        if (!store)
            return fallback;
        const v = store.value(key, fallback);
        return (v === undefined || v === null || ("" + v).trim() === "") ? fallback : "" + v;
    }
    function num(key, fallback) {
        const v = Number(str(key, "nan"));
        return isFinite(v) ? v : fallback;
    }

    readonly property string position: str("Bar/position", "")
    readonly property string style: str("Bar/style", "")
    readonly property bool hidden: str("Bar/hidden", "1") !== "0"
    readonly property real thickness: num("Bar/thickness", 0)
    readonly property real slab: num("Bar/slab", 0)
    readonly property real endRadius: Math.max(0, num("Bar/endRadius", 0))
    readonly property real spanStart: num("Bar/spanStart", 0)
    readonly property real spanEnd: num("Bar/spanEnd", 0)

    readonly property bool isVertical: position === "left" || position === "right"
    // The slab's own axis, for a sanity bound on its thickness.
    readonly property real across: isVertical ? geo.width : geo.height

    // A corrupt file parses some keys, so every one is gated and the screen must be ours.
    readonly property bool attached:
        (isVertical || position === "top" || position === "bottom")
        && str("Bar/solid", "0") === "1"
        && (style === "solid" || style === "fill" || style === "notched")
        && !hidden
        && geo.width > 0 && str("Screen/geometry", "") === geo.width + "x" + geo.height
                                                          + "+" + geo.x + "+" + geo.y
        && thickness > 0 && slab >= thickness && slab <= across / 3

    // Without a span we know the slab's depth but not its extent, so nothing may go square.
    readonly property bool hasSpan: attached && spanEnd > spanStart
}
