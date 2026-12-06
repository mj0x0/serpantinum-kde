// Stub, not a port: the ported faces branch on Festive.decorations, which is always
// false here, so only the colour roles they read need to resolve.
pragma Singleton

import QtQuick
import Quickshell

Singleton {
    readonly property bool decorations: false

    readonly property color red:   ThemeBackend.red
    readonly property color green: ThemeBackend.green
    readonly property color blue:  ThemeBackend.blue
    readonly property color gold:  ThemeBackend.yellow
    readonly property color cream: ThemeBackend.text
}
