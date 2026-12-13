// Today's screen time: pill, text, circle and wave styles over the ScreenTime singleton.
// serpantinum v2's bar/faces/wellbeing/WellbeingFace.qml on our bar chassis.
import "../../../services/audio"
import "../../../services/focustime"
import "../../../services/reusables"
import "../../../services/settings"
import "../../../services/theme"
import "../../focustime"
import QtQuick

Rectangle {
    id: wb
    required property var barWindow
    required property var mocha
    property bool vertical: false
    property bool placed: true
    property bool grouped: false
    property real targetX: 0
    property real targetY: 0

    readonly property string style: barWindow.wellbeingStyle
    readonly property bool isText: style === "text"
    readonly property bool isWave: style === "wave"
    readonly property bool isRing: style === "circle" || isWave
    readonly property bool hasBackground: !isText && !isRing
    readonly property bool showTime: ShellSettings.value("bar.wellbeingShowTime", true) !== false
    readonly property real lineThickness: {
        var v = Number(ShellSettings.value("bar.wellbeingLineThickness", 2));
        return isFinite(v) ? Math.max(1, Math.min(5, v)) : 2;
    }

    // Only reads the state file while the module is actually on the bar.
    SubscriptionGate {
        target: ScreenTime
        wanted: wb.placed && wb.showLayout
    }

    readonly property int seconds: ScreenTime.totalSeconds
    property real shownRatio: ScreenTime.clampedProgress
    Behavior on shownRatio { NumberAnimation { duration: 600; easing.type: Easing.OutQuint } }

    readonly property string accentName: "" + ShellSettings.value("bar.wellbeingAccent", "teal")
    readonly property color tone: mocha[accentName] !== undefined ? mocha[accentName] : mocha.teal
    readonly property string glyph: "\u{f0379}"
    readonly property string timeText: {
        let h = Math.floor(wb.seconds / 3600);
        let m = Math.floor((wb.seconds % 3600) / 60);
        if (h > 0 && wb.vertical) return h + ":" + String(m).padStart(2, "0");
        return ScreenTime.formatTime(wb.seconds);
    }

    // Upstream BarModule's isCompact: grouped, or a distinct pill on a solid bar.
    readonly property bool compact: grouped || (barWindow.isSolid && barWindow.distinctPills)
    readonly property real glyphSize: barWindow.s(isRing ? (compact ? 10 : 12) : 14)

    readonly property real circleSize: barWindow.s(compact ? 22 : 28)
    readonly property real chipThick: barWindow.s(compact ? 28 : 30)
    readonly property real innerPad: hasBackground ? barWindow.s(vertical ? 6 : (compact ? 12 : 14)) : 0
    readonly property real contentAlong: isRing
        ? (vertical ? ringBox.implicitHeight : ringBox.implicitWidth)
        : (vertical ? lineBox.implicitHeight : lineBox.implicitWidth)
    readonly property real contentLength: contentAlong + innerPad * 2
    // Bat does the same: a bare text style needs its own breathing room, a chassis does not.
    readonly property real endPad: barWindow.s(isText ? 20 : (compact ? 8 : 10))
    readonly property real targetWidth: (placed && !vertical && contentAlong > 0) ? contentLength + endPad : 0
    readonly property real targetHeight: (placed && vertical && contentAlong > 0) ? contentLength + endPad : 0

    x: vertical ? Math.round((parent.width - width) / 2) : targetX
    y: vertical ? targetY : Math.round((parent.height - height) / 2)
    width: vertical ? (grouped ? barWindow.groupedThick : barWindow.pillThick) : targetWidth
    height: vertical ? targetHeight : (grouped ? barWindow.groupedThick : barWindow.pillThick)
    Behavior on x { enabled: barWindow.startupCascadeFinished && !wb.vertical; NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
    Behavior on y { enabled: barWindow.startupCascadeFinished && wb.vertical; NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
    visible: placed && (vertical ? height : width) > 0
    clip: true

    color: (grouped || isText) ? "transparent" : barWindow.pillBg
    radius: barWindow.pillRadius
    border.width: (grouped || isText) ? 0 : 1
    border.color: Qt.rgba(mocha.text.r, mocha.text.g, mocha.text.b, 0.05 * barWindow.pillBorderAlpha)

    property bool showLayout: false
    Timer { running: barWindow.isStartupReady && barWindow.isDataReady; interval: 100; onTriggered: wb.showLayout = true }
    opacity: showLayout ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }

    // Upstream's ClickButton: only the pill style gets a chip inside the module chassis.
    Rectangle {
        visible: wb.hasBackground
        anchors.centerIn: parent
        width: wb.vertical ? wb.chipThick : wb.contentLength
        height: wb.vertical ? wb.contentLength : wb.chipThick
        radius: barWindow.innerRadius
        color: wb.compact ? Qt.lighter(mocha.surface0, 1.18) : mocha.surface0
    }

    component TimeLabel: Text {
        visible: wb.showTime
        text: wb.timeText
        font.family: Fonts.ui
        font.pixelSize: barWindow.s(wb.vertical ? 10 : 12)
        font.bold: true
        color: wbMouse.containsMouse ? Qt.lighter(mocha.text, 1.15) : mocha.text
        Behavior on color { ColorAnimation { duration: 150 } }
    }

    // --- pill and text: glyph, optional time, and a thin progress track under them ---
    Column {
        id: lineBox
        visible: !wb.isRing
        anchors.centerIn: parent
        spacing: barWindow.s(wb.vertical ? 1 : 2)

        AxisFlow {
            id: lineRow
            anchors.horizontalCenter: parent.horizontalCenter
            vertical: wb.vertical
            horizontalItemAlignment: Grid.AlignHCenter
            verticalItemAlignment: Grid.AlignVCenter
            spacing: barWindow.s(wb.vertical ? 1 : 4)

            Text {
                text: wb.glyph
                font.family: "Iosevka Nerd Font"
                font.pixelSize: wb.glyphSize
                color: wbMouse.containsMouse ? Qt.lighter(wb.tone, 1.15) : wb.tone
                Behavior on color { ColorAnimation { duration: 150 } }
            }
            TimeLabel {}
        }

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: wb.vertical ? barWindow.s(16) : Math.max(barWindow.s(16), lineRow.implicitWidth)
            height: barWindow.s(2)
            radius: height / 2
            color: Qt.rgba(mocha.overlay0.r, mocha.overlay0.g, mocha.overlay0.b, 0.35)

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: parent.width * wb.shownRatio
                radius: parent.radius
                color: wb.tone
            }
        }
    }

    // --- circle and wave: the shared gauge shader, glyph centred, time beside it ---
    AxisFlow {
        id: ringBox
        visible: wb.isRing
        anchors.centerIn: parent
        vertical: wb.vertical
        horizontalItemAlignment: Grid.AlignHCenter
        verticalItemAlignment: Grid.AlignVCenter
        spacing: barWindow.s(wb.vertical ? 2 : (wb.compact ? 5 : 6))

        Item {
            width: wb.circleSize
            height: wb.circleSize

            ShaderEffect {
                anchors.fill: parent
                property vector2d itemSize: Qt.vector2d(width, height)
                property real fillRatio: wb.shownRatio
                property real strokeWidth: wb.lineThickness * barWindow.s(100) / 100
                property real useSineWave: wb.isWave ? 1.0 : 0.0
                property color accentColor: wbMouse.containsMouse ? Qt.lighter(wb.tone, 1.15) : wb.tone
                property vector4d params: Qt.vector4d(barWindow.s(0.9), 0.0, 0.0, 0.0)

                fragmentShader: Qt.resolvedUrl("../../../services/reusables/assets/shaders/gauges/circular_wave_gauge.frag.qsb")
            }

            Text {
                anchors.centerIn: parent
                text: wb.glyph
                font.family: "Iosevka Nerd Font"
                font.pixelSize: wb.glyphSize
                color: mocha.text
            }
        }

        TimeLabel {}
    }

    MouseArea {
        id: wbMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: { Sounds.playSfx("system/quick_click.wav"); FocusTimeState.toggle(); }
    }
}
