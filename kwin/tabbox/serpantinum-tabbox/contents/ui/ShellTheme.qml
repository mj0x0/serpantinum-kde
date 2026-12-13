// The shell's look for a switcher that cannot import Quickshell: matugen writes
// kwin-switcher.conf, and every value falls back to the literal the shell ships.
import QtQuick

QtObject {
    id: root

    property var store: load()

    function load() {
        const c = Qt.createComponent("IniStore.qml", Component.PreferSynchronous);
        return c.status === Component.Ready ? c.createObject(root) : null;
    }

    function str(key, fallback) {
        if (!store)
            return fallback;
        const v = store.value(key, fallback);
        return (v === undefined || v === null || ("" + v).trim() === "") ? fallback : "" + v;
    }
    function hex(key, fallback) {
        const v = str(key, fallback);
        return /^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$/.test(v) ? v : fallback;
    }
    // MatugenColors.qml's switch: a static theme carries its own named roles.
    readonly property bool isStatic: str("Theme/name", "matugen") !== "matugen"
    function role(md3, named, fallback) {
        return hex(isStatic ? "Named/" + named : "Md3/" + md3, fallback);
    }

    readonly property color base: role("surface", "base", "#0c141b")
    readonly property color text: role("on_surface", "text", "#dce3ed")
    readonly property color subtext0: role("on_surface_variant", "subtext0", "#c0c7d1")
    readonly property color surface1: role("surface_container_high", "surface1", "#232b32")
    readonly property color surface2: role("surface_container_highest", "surface2", "#2e363d")
    readonly property color mauve: role("primary", "mauve", "#93ccff")

    readonly property string uiFont: str("Ui/font", "JetBrains Mono")

    // Opacity.qml floors at 20; a value the hook could not write means a damaged file.
    readonly property real surfaceAlpha: {
        const v = Number(str("Ui/opacity", "100"));
        return (isFinite(v) && v >= 0 && v <= 100 ? Math.max(20, v) : 100) / 100;
    }
    function faded(c) { return Qt.alpha(c, surfaceAlpha); }

    // Radius.qml including its unset case: no ui.radius means per-call literals.
    readonly property var rawRadius: Number(str("Ui/radius", "unset"))
    readonly property bool radiusActive: isFinite(rawRadius)
    readonly property real radius: radiusActive ? Math.round(Math.max(0, Math.min(64, rawRadius))) : 8
    function outer(fb) { return radiusActive ? radius : fb; }
    function inner(fb, cap) { return radiusActive ? Math.min(radius, cap === undefined ? fb : cap) : fb; }
    function inset(fb, by) { return radiusActive ? Math.max(0, radius - by) : fb; }
    function chassis(fb) { return radiusActive ? (radius <= 16 ? radius * 2 : Math.min(32, 32 - 16 * Math.exp(-(radius - 16) / 12))) : fb; }
}
