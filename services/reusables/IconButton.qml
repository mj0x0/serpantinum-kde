import "../audio"
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import "../shims"

Item {
    id: root
    implicitWidth: size
    implicitHeight: size

    property int size: 44
    property int cornerRadius: 12

    property string buttonIcon: ""
    property int iconFontSize: 18
    property int iconOffsetX: 0
    property int iconOffsetY: 0

    property color accentColor: "#89b4fa"
    property color textColor: "#11111b"
    property real bgOpacity: 1.0

    property bool action_highlight: false
    property string clickSound: "reusables/iconbutton/click.wav"

    signal clicked()
    signal triggered()

    property real flashOpacity: 0.0
    property real popScale: 1.0

    property bool isHoveredOrHighlighted: (btnMa.containsMouse || root.action_highlight) && root.enabled

    // Centre the glyph's ink, not its advance box; Nerd Font icons overhang it unevenly.
    property bool centerInk: false
    FontMetrics { id: inkMetrics; font.family: "Iosevka Nerd Font"; font.pixelSize: root.iconFontSize }
    readonly property rect inkRect: inkMetrics.tightBoundingRect(root.buttonIcon)
    readonly property real inkDx: Math.round(inkMetrics.advanceWidth(root.buttonIcon) / 2 - (inkRect.x + inkRect.width / 2))
    readonly property real inkDy: Math.round(inkMetrics.height / 2 - (inkMetrics.ascent + inkRect.y + inkRect.height / 2))

    Rectangle {
        id: btnShape
        anchors.fill: parent
        radius: root.cornerRadius
        clip: true
        color: !root.enabled ? root.accentColor : (btnMa.pressed ? Qt.darker(root.accentColor, 1.12) : (root.isHoveredOrHighlighted ? Qt.lighter(root.accentColor, 1.12) : root.accentColor))
        opacity: root.enabled ? root.bgOpacity : root.bgOpacity * 0.5

        Behavior on color { ColorAnimation { duration: 180 } }
        Behavior on opacity { NumberAnimation { duration: 180 } }

        scale: (!root.enabled ? 1.0 : (btnMa.pressed ? 1.08 : (root.isHoveredOrHighlighted ? 1.04 : 1.0))) * root.popScale
        Behavior on scale { NumberAnimation { duration: 250; easing.type: Easing.OutQuint } }

        SequentialAnimation {
            id: btnPopAnim
            NumberAnimation { target: root; property: "popScale"; to: 1.1; duration: 110; easing.type: Easing.OutQuad }
            NumberAnimation { target: root; property: "popScale"; to: 1.0; duration: 420; easing.type: Easing.OutQuint }
        }

        Text {
            anchors.centerIn: parent
            // centerInk is the measurement; iconOffsetX/Y stay available on top of it, for a
            // glyph whose optical centre is not its ink centre.
            anchors.horizontalCenterOffset: (root.centerInk ? root.inkDx : 0) + root.iconOffsetX
            anchors.verticalCenterOffset: (root.centerInk ? root.inkDy : 0) + root.iconOffsetY
            text: root.buttonIcon
            font.family: "Iosevka Nerd Font"
            font.pixelSize: root.iconFontSize
            color: root.textColor
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }

        Rectangle {
            anchors.fill: parent
            radius: root.cornerRadius
            color: "#ffffff"
            opacity: root.flashOpacity
            PropertyAnimation on opacity { id: btnFlashAnim; to: 0; duration: 400; easing.type: Easing.OutExpo }
        }

        MouseArea {
            id: btnMa
            anchors.fill: parent
            hoverEnabled: root.enabled
            enabled: root.enabled
            cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor

            onClicked: {
                if (!root.enabled) return;
                btnPopAnim.start();
                root.flashOpacity = 0.4;
                btnFlashAnim.start();
                if (typeof Sounds !== "undefined") {
                    Sounds.playSfx(root.clickSound);
                }
                root.clicked();
                root.triggered();
            }
        }
    }
}
