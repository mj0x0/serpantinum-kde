// Bluetooth: visible only while the adapter is on; opens the Bluetooth popup beneath itself.
import "../../../services/settings"
import "../../../services/audio"
import "../../bluetooth"
import "../../../services/theme"
import QtQuick

StatusWidget {
    id: bt
    active: barWindow.btEnabled
    accentKey: "bar.btAccent"
    stockAccent: Colors.md3.secondary
    // Not the label's `visible`: that getter is effective, so it loops back through width.
    readonly property bool labelShown: !bt.vertical && bt.showName && btLabel.text !== ""
    subWidth: labelShown ? btRow.implicitWidth + (bt.isCompact ? barWindow.s(22) : barWindow.s(24)) : bt.cell
    readonly property bool showName: ShellSettings.value("bar.btShowName", true) !== false
    hovered: btMouse.containsMouse

    function reportPos() {
        var c = bt.reportCenter();
        BluetoothState.iconCenterX = c.x;
        BluetoothState.iconCenterY = c.y;
    }
    onXChanged: reportPos()
    onYChanged: reportPos()
    onWidthChanged: reportPos()
    Component.onCompleted: reportPos()
    Connections {
        target: BluetoothState
        function onOpenChanged() { if (BluetoothState.open) bt.reportPos(); }
    }

    Rectangle {
        anchors.fill: parent
        radius: bt.subRadius
        opacity: (barWindow.isBtOn && bt.fillVisible) ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 300 } }
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: bt.stateAccent }
            GradientStop { position: 1.0; color: bt.accentHi }
        }
    }
    Row {
        id: btRow
        anchors.verticalCenter: parent.verticalCenter
        x: (parent.width - width) / 2
        spacing: bt.isCompact ? barWindow.s(7) : barWindow.s(8)
        Text { anchors.verticalCenter: parent.verticalCenter; text: barWindow.btIcon; font.family: "Iosevka Nerd Font"; font.pixelSize: bt.isCompact ? barWindow.s(15) : barWindow.s(16); color: barWindow.isBtOn ? bt.onColor : bt.offColor }
        Text {
            id: btLabel
            anchors.verticalCenter: parent.verticalCenter
            text: barWindow.btDevice
            visible: bt.labelShown
            font.family: Fonts.ui; font.pixelSize: bt.isCompact ? barWindow.s(12) : barWindow.s(13); font.weight: Font.Black
            color: barWindow.isBtOn ? bt.onColor : bt.offText
            width: Math.min(implicitWidth, bt.isCompact ? barWindow.s(96) : barWindow.s(100)); elide: Text.ElideRight
        }
    }
    MouseArea { id: btMouse; hoverEnabled: true; anchors.fill: parent; onClicked: { Sounds.playSfx("system/quick_click.wav"); BluetoothState.toggle(); } }
}
