// The blur region behind one AttachedSurface, in its host window's coordinates.
// A window wires this into BackgroundEffect.blurRegion so the frost follows the exact
// body the field paints, corners included, and collapses with it on hide.
import QtQuick
import Quickshell

Region {
    property var surface: null
    readonly property var body: (surface && surface.blurRects.length > 0) ? surface.blurRects[0] : null

    x: body ? body.x : 0
    y: body ? body.y : 0
    width: body ? body.w : 0
    height: body ? body.h : 0
    topLeftRadius: body ? body.tl : 0
    topRightRadius: body ? body.tr : 0
    bottomRightRadius: body ? body.br : 0
    bottomLeftRadius: body ? body.bl : 0
}
