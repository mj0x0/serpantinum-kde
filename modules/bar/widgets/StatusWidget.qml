// Base for the split status pills: the old StatusPill's sub-pill chrome inside a bar
// pill that vanishes when the widget is grouped, since the group then draws one pill.
// Publishes targetWidth/targetHeight (0 when collapsed) for the placement engine.
import "../../../services/settings"
import QtQuick

Rectangle {
    id: root
    required property var barWindow
    required property var mocha
    property bool vertical: false
    property bool grouped: false
    // Upstream BarModule: inside a group, or a distinct pill on a solid bar, steps its contents down a size.
    readonly property bool isCompact: grouped || (barWindow.isSolid && barWindow.distinctPills)
    readonly property real subRadius: Math.max(0, barWindow.innerRadius - (isCompact ? barWindow.s(1) : 0))
    property bool placed: true
    property bool active: true
    property bool revealed: false
    property int revealDelay: 0
    property bool hovered: false
    // One icon cell along the bar, the same number on both axes.
    readonly property real cell: isCompact ? barWindow.s(26) : barWindow.s(28)
    property real subWidth: cell
    property real subHeight: cell
    property real targetX: 0
    property real targetY: 0
    readonly property real pillHeight: isCompact ? barWindow.s(32) : barWindow.s(34)
    default property alias content: sub.data
    property alias sub: sub
    // Solid styles swallow this inner pill too, the way pillBg drops the outer one;
    // hover still answers, or a naked icon would have no affordance at all.
    readonly property bool nakedIcons: barWindow.isSolid && !barWindow.distinctPills
    // With no fill behind it, an active glyph carries the accent itself instead of
    // being knocked out dark. Each widget sets its own accent.
    // accentKey names a setting holding a palette role; unset keeps the stock pair.
    property string accentKey: ""
    property color stockAccent: mocha.text
    property color stockAccentHi: Qt.lighter(stockAccent, 1.3)
    readonly property string accentName: accentKey !== "" ? "" + ShellSettings.value(accentKey, "") : ""
    readonly property bool accentSet: accentName !== "" && mocha[accentName] !== undefined
    readonly property color stateAccent: accentSet ? mocha[accentName] : stockAccent
    readonly property color accentHi: accentSet ? Qt.lighter(stateAccent, 1.3) : stockAccentHi
    readonly property bool fillVisible: !nakedIcons
    readonly property color onColor: nakedIcons ? stateAccent : mocha.base
    // Naked state reads by chroma alone, so the off side dims a step to keep the gap.
    readonly property color offColor: nakedIcons ? mocha.overlay2 : mocha.subtext0
    readonly property color offText: nakedIcons ? mocha.subtext0 : mocha.text
    property color subColor: hovered ? Qt.rgba(mocha.surface1.r, mocha.surface1.g, mocha.surface1.b, 0.6)
                                     : (nakedIcons ? "transparent"
                                                   : Qt.rgba(mocha.surface0.r, mocha.surface0.g, mocha.surface0.b, 0.4))

    readonly property real pad: grouped ? 0 : barWindow.s(20)
    readonly property real targetWidth: (placed && active && !vertical) ? subWidth + pad : 0
    readonly property real targetHeight: (placed && active && vertical) ? subHeight + pad : 0

    x: vertical ? Math.round((parent.width - width) / 2) : targetX
    y: vertical ? targetY : Math.round((parent.height - height) / 2)
    width: vertical ? (grouped ? barWindow.groupedThick : barWindow.pillThick) : targetWidth
    height: vertical ? targetHeight : (grouped ? barWindow.groupedThick : barWindow.pillThick)
    Behavior on x { enabled: barWindow.startupCascadeFinished && !root.vertical; NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
    Behavior on y { enabled: barWindow.startupCascadeFinished && root.vertical; NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
    Behavior on width { enabled: !root.vertical; NumberAnimation { duration: 500; easing.type: Easing.OutQuint } }
    Behavior on height { enabled: root.vertical; NumberAnimation { duration: 500; easing.type: Easing.OutQuint } }
    visible: placed && ((vertical ? height : width) > 0 || opacity > 0)
    clip: true

    color: grouped ? "transparent" : barWindow.pillBg
    radius: barWindow.pillRadius
    border.width: grouped ? 0 : 1
    border.color: Qt.rgba(mocha.text.r, mocha.text.g, mocha.text.b, 0.08 * barWindow.pillBorderAlpha)

    // Staggered reveal, as the old status cluster did.
    property bool initAnimTrigger: false
    Timer { running: root.revealed && !root.initAnimTrigger; interval: root.revealDelay; onTriggered: root.initAnimTrigger = true }
    opacity: initAnimTrigger ? 1 : 0
    transform: Translate { y: root.initAnimTrigger ? 0 : barWindow.s(15); Behavior on y { NumberAnimation { duration: 500; easing.type: Easing.OutBack } } }
    Behavior on opacity { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }

    function reportCenter() {
        return root.mapToItem(null, root.width / 2, root.height / 2);
    }

    Rectangle {
        id: sub
        anchors.centerIn: parent
        width: root.vertical ? root.pillHeight : root.subWidth
        height: root.vertical ? root.subHeight : root.pillHeight
        radius: root.subRadius
        color: root.subColor
        clip: true
        scale: root.hovered ? 1.05 : 1.0
        Behavior on scale { NumberAnimation { duration: 250; easing.type: Easing.OutExpo } }
        Behavior on color { ColorAnimation { duration: 200 } }
        Behavior on width { enabled: !root.vertical; NumberAnimation { duration: 500; easing.type: Easing.OutQuint } }
        Behavior on height { enabled: root.vertical; NumberAnimation { duration: 500; easing.type: Easing.OutQuint } }
    }
}
