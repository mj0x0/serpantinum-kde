// One edge's strip and pill. Input lands only inside the mask: a thin strip
// while idle, strip plus pill while revealed — everything else clicks through.
import "../../services/layout"
import "../../services/reusables" as V2
import "../../services/theme"
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: edgeWindow

    required property bool isLeft
    property bool active: false

    anchors { left: isLeft; right: !isLeft }
    exclusiveZone: 0
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "on-screen-display"
    WlrLayershell.layer: WlrLayer.Overlay
    focusable: false
    color: "transparent"
    visible: active

    readonly property real areaH: screen ? screen.height : Screen.height
    readonly property real areaW: screen ? screen.width : Screen.width
    Scaler { id: scaler; currentWidth: edgeWindow.areaW }
    function s(val) { return scaler.s(val) }
    MatugenColors { id: mocha }

    implicitWidth: Math.round(s(36))
    implicitHeight: Math.round(areaH / 3)

    property bool shown: false
    readonly property bool revealed: hover.hovered
    onRevealedChanged: {
        if (revealed) { hideDelay.stop(); shown = true; }
        else hideDelay.restart();
    }
    onActiveChanged: if (!active) { hideDelay.stop(); shown = false; }
    Timer { id: hideDelay; interval: 350; onTriggered: edgeWindow.shown = false }

    mask: Region { item: maskZone }
    Item {
        id: maskZone
        anchors.verticalCenter: parent.verticalCenter
        height: parent.height
        width: edgeWindow.shown ? edgeWindow.s(30) : edgeWindow.s(5)
        x: edgeWindow.isLeft ? 0 : parent.width - width
    }

    BackgroundEffect.blurRegion: Blur.enabled && pillSurface.blurRects.length > 0 ? bodyBlur : null
    V2.SurfaceBlur { id: bodyBlur; surface: pillSurface }

    V2.AttachedSurface {
        id: pillSurface
        kind: "scrollarrow"
        visible: pill.opacity > 0.001
        opacity: pill.opacity
        color: mocha.base
        edges: [edgeWindow.isLeft ? "left" : "right"]
        rects: {
            const r = Radius.outer(edgeWindow.s(10));
            const q = edgeWindow.isLeft ? [0, r, r, 0] : [r, 0, 0, r];
            return [{ x: pill.x, y: pill.y, w: pill.width, h: pill.height, r: q }];
        }
    }

    Item {
        anchors.fill: parent
        HoverHandler { id: hover }

        Item {
            id: pill
            width: edgeWindow.s(22)
            height: edgeWindow.s(56)
            anchors.verticalCenter: parent.verticalCenter
            x: edgeWindow.isLeft ? slide : parent.width - width - slide
            opacity: edgeWindow.shown ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 160 } }
            // Peeks out of the edge as it fades in.
            property real slide: edgeWindow.shown ? 0 : -width / 2
            Behavior on slide { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            Text {
                anchors.centerIn: parent
                text: edgeWindow.isLeft ? "\u{f0141}" : "\u{f0142}"
                font.family: Fonts.icons
                font.pixelSize: edgeWindow.s(16)
                color: pillTap.pressed ? mocha.mauve : (edgeWindow.revealed ? mocha.text : mocha.subtext1)
            }

            MouseArea {
                id: pillTap
                anchors.fill: parent
                enabled: pill.opacity > 0.5
                onClicked: Quickshell.execDetached(["qdbus6", "org.kde.kglobalaccel",
                                                    "/component/kwin", "invokeShortcut",
                                                    edgeWindow.isLeft ? "PoloniumActivateLeft"
                                                                      : "PoloniumActivateRight"])
            }
        }
    }
}
