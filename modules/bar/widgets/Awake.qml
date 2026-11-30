// Keep-awake: occupies the bar only while the inhibition is held.
import "../../../services/audio"
import "../../../services/keepawake"
import "../../../services/theme"
import QtQuick

StatusWidget {
    id: awake
    accentKey: "bar.awakeAccent"
    stockAccent: Colors.palette.secondary60
    stockAccentHi: Colors.palette.secondary80
    active: KeepAwakeState.active
    subWidth: awakeRow.implicitWidth + barWindow.s(12)
    hovered: awakeMouse.containsMouse

    Rectangle {
        anchors.fill: parent
        radius: barWindow.innerRadius
        opacity: (KeepAwakeState.active && awake.fillVisible) ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 300 } }
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: awake.stateAccent }
            GradientStop { position: 1.0; color: awake.accentHi }
        }
    }
    Row {
        id: awakeRow
        anchors.verticalCenter: parent.verticalCenter
        x: (parent.width - width) / 2
        spacing: barWindow.s(8)
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "\u{f0176}"
            font.family: "Iosevka Nerd Font"; font.pixelSize: barWindow.s(16)
            color: KeepAwakeState.active ? awake.onColor : awake.offText
            Behavior on color { ColorAnimation { duration: 300 } }
        }
    }
    MouseArea { id: awakeMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { Sounds.playSfx("system/quick_click.wav"); KeepAwakeState.toggle(); } }
}
