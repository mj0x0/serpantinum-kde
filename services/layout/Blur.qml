pragma Singleton

import "../settings"
import QtQuick
import Quickshell

// ui.blur, the one shell-wide frost knob: every compositor BackgroundEffect.blurRegion
// in the shell gates on this. Surface alpha is its own shell-wide knob (ui.opacity).
Singleton {
    readonly property bool enabled: ShellSettings.value("ui.blur", false) === true
}
