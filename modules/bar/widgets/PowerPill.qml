// Apps keeping the machine awake, with their count; collapses while none do. The 8 s
// grace rides out apps that drop and re-request (Firefox measured at 4.8-7.1 s).
import "../../../services/audio"
import "../../power"
import "../../../services/power"
import "../../../services/theme"
import QtQuick

StatusWidget {
    id: power
    readonly property int count: PowerInfo.activeCount
    readonly property bool holding: count > 0 || PowerInfo.screenBlocked || PowerInfo.sleepBlocked
    property bool shownHold: false
    onHoldingChanged: {
        if (holding) { hideGrace.stop(); shownHold = true; }
        else hideGrace.restart();
    }
    Timer { id: hideGrace; interval: 8000; onTriggered: power.shownHold = false }
    // base16's magenta slot; base16 isn't lightness-controlled, so floor it to keep the dark text readable.
    readonly property color accent: {
        var c = Colors.base16.base0d;
        return Qt.hsla(Math.max(0, c.hslHue), c.hslSaturation, Math.max(c.hslLightness, 0.55), 1);
    }

    active: shownHold
    accentKey: "bar.powerAccent"
    stockAccent: power.accent
    // Not the label's `visible`: that getter is effective, so it loops back through width.
    readonly property bool labelShown: !power.vertical && power.count > 0
    subWidth: labelShown ? powerRow.implicitWidth + (power.isCompact ? barWindow.s(22) : barWindow.s(24)) : power.cell
    hovered: powerMouse.containsMouse

    function reportPos() {
        var c = power.reportCenter();
        PowerState.iconCenterX = c.x;
        PowerState.iconCenterY = c.y;
    }
    onXChanged: reportPos()
    onYChanged: reportPos()
    onWidthChanged: reportPos()
    Component.onCompleted: { shownHold = holding; reportPos(); }
    Connections {
        target: PowerState
        function onOpenChanged() { if (PowerState.open) power.reportPos(); }
    }

    Rectangle {
        anchors.fill: parent
        radius: power.subRadius
        opacity: (power.shownHold && power.fillVisible) ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 300 } }
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: power.stateAccent; Behavior on color { ColorAnimation { duration: 400 } } }
            GradientStop { position: 1.0; color: power.accentHi; Behavior on color { ColorAnimation { duration: 400 } } }
        }
    }
    Row {
        id: powerRow
        anchors.verticalCenter: parent.verticalCenter
        x: (parent.width - width) / 2
        spacing: power.isCompact ? barWindow.s(5) : barWindow.s(6)
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "\u{f04b3}"
            font.family: "Iosevka Nerd Font"; font.pixelSize: power.isCompact ? barWindow.s(15) : barWindow.s(16)
            color: power.onColor
        }
        Text {
            id: powerLabel
            anchors.verticalCenter: parent.verticalCenter
            visible: power.labelShown
            text: power.count
            font.family: Fonts.ui; font.pixelSize: power.isCompact ? barWindow.s(12) : barWindow.s(13); font.weight: Font.Black
            color: power.onColor
        }
    }
    MouseArea { id: powerMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { Sounds.playSfx("system/quick_click.wav"); PowerState.toggle(); } }
}
