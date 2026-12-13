// Stub, not a port: upstream's liquid-glass fill draws nothing while
// ThemeBackend.liquidGlass is false, which it always is here. Carrying the
// name and its properties keeps the ported faces byte-identical; every
// `glass.active ? ... : ...` in them takes the plain branch. Not a backdrop,
// not a blur - it paints nothing at all.

import QtQuick

Item {
    id: root

    property real radius: 0
    property real topLeftRadius: radius
    property real topRightRadius: radius
    property real bottomLeftRadius: radius
    property real bottomRightRadius: radius
    property color tintColor: "transparent"
    property real tintAmount: 0
    property real tintStrength: 0
    property real shadow: 0
    property real press: 0
    property bool allowed: true
    property bool forceClear: false

    readonly property bool isGlassFill: true
    readonly property bool active: false
    readonly property Item backdrop: null
}
