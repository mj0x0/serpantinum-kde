// Stub, not a port, in the shape of GlassFill: upstream's travelling lens draws nothing
// while ThemeBackend.liquidGlass is false, which it always is here. Carrying the name
// and its properties keeps the ported faces byte-identical; every `lens.glassActive ?
// ... : ...` in them takes the plain branch.

import QtQuick

Item {
    property bool shown: false
    property bool instant: false
    property bool allowed: true
    property real targetX: 0
    property real targetY: 0
    property real targetWidth: 0
    property real targetHeight: 0
    property real radius: 0
    property color tintColor: "transparent"
    property real tintAmount: 0
    property real tintStrength: 0
    property real shadow: 0
    property real restPress: 0
    property real press: 0
    property real magnify: 0
    property bool forceClear: false

    readonly property bool glassActive: false
}
