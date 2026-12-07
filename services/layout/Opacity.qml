pragma Singleton

import "../settings"
import QtQuick
import Quickshell

// ui.opacity, the one shell-wide surface-alpha knob: every chassis in the shell paints
// through this (services/reusables/AttachedSurface.qml carries the 12 field windows).
// Seeded from the retired bar.opacity so a converged bar keeps the alpha it had.
Singleton {
    // Floored at 20: a 0 would hide every surface including the Settings window itself.
    readonly property int percent: {
        var v = Number(ShellSettings.value("ui.opacity", ShellSettings.value("bar.opacity", 100)));
        return Math.round(isFinite(v) ? Math.max(20, Math.min(100, v)) : 100);
    }
    readonly property real value: percent / 100

    // Upstream's ThemeBackend.faded: a surface colour at the shell alpha.
    function faded(c) { return Qt.alpha(c, value) }
}
