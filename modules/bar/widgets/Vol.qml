// Volume: click opens the audio popup, right-click mutes, wheel nudges 5%.
import "../../../services/settings"
import "../../volume"
import "../../../services/audio"
import "../../../services/theme"
import QtQuick

StatusWidget {
    id: vol
    accentKey: "bar.volAccent"
    stockAccent: Colors.md3.tertiary
    // Not the label's `visible`: that getter is effective, so it loops back through width.
    readonly property bool labelShown: !vol.vertical && vol.showPercent
    subWidth: labelShown ? volRow.implicitWidth + (vol.isCompact ? barWindow.s(22) : barWindow.s(24)) : vol.cell
    readonly property bool showPercent: ShellSettings.value("bar.volShowPercent", true) !== false
    hovered: volMouse.containsMouse

    function reportPos() {
        var c = vol.reportCenter();
        VolumeState.iconCenterX = c.x;
        VolumeState.iconCenterY = c.y;
    }
    onXChanged: reportPos()
    onYChanged: reportPos()
    onWidthChanged: reportPos()
    Component.onCompleted: reportPos()
    Connections {
        target: VolumeState
        function onOpenChanged() { if (VolumeState.open) vol.reportPos(); }
    }

    Rectangle {
        anchors.fill: parent
        radius: vol.subRadius
        opacity: (barWindow.isSoundActive && vol.fillVisible) ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 300 } }
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: vol.stateAccent }
            GradientStop { position: 1.0; color: vol.accentHi }
        }
    }
    Row {
        id: volRow
        anchors.verticalCenter: parent.verticalCenter
        x: (parent.width - width) / 2
        spacing: vol.isCompact ? barWindow.s(7) : barWindow.s(8)
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: barWindow.volIcon; font.family: "Iosevka Nerd Font"; font.pixelSize: vol.isCompact ? barWindow.s(15) : barWindow.s(16)
            color: barWindow.isSoundActive ? vol.onColor : vol.offColor
        }
        Text {
            id: volLabel
            visible: vol.labelShown
            anchors.verticalCenter: parent.verticalCenter
            text: barWindow.volPercent
            font.family: Fonts.ui; font.pixelSize: vol.isCompact ? barWindow.s(12) : barWindow.s(13); font.weight: Font.Black
            color: barWindow.isSoundActive ? vol.onColor : vol.offText
        }
    }
    MouseArea {
        id: volMouse
        hoverEnabled: true
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: mouse => {
            Sounds.playSfx("system/quick_click.wav");
            if (mouse.button === Qt.RightButton) { if (Audio.defaultSink) Audio.toggleMute(Audio.defaultSink); }
            else VolumeState.toggle();
        }
        property int acc: 0
        onWheel: wheel => {
            acc += wheel.angleDelta.y;
            while (Math.abs(acc) >= 120) {
                var step = acc > 0 ? 5 : -5;
                acc -= acc > 0 ? 120 : -120;
                if (Audio.defaultSink) Audio.setVolume(Audio.defaultSink, Math.max(0, Math.min(100, barWindow.volPct + step)));
            }
        }
    }
}
