// WiFi / ethernet / VPN state; opens the network popup beneath itself.
import "../../../services/settings"
import "../../../services/audio"
import "../../../services/network"
import "../../network"
import "../../../services/theme"
import QtQuick
import Quickshell

StatusWidget {
    id: net
    accentKey: "bar.networkAccent"
    stockAccent: Colors.md3.primary
    // Not the label's `visible`: that getter is effective, so it loops back through width.
    readonly property bool labelShown: !net.vertical && net.showLabel && netLabel.text !== ""
    subWidth: labelShown ? netRow.implicitWidth + (net.isCompact ? barWindow.s(22) : barWindow.s(24)) : net.cell
    readonly property bool showLabel: ShellSettings.value("bar.networkShowLabel", true) !== false
    hovered: netMouse.containsMouse

    function reportPos() {
        var c = net.reportCenter();
        NetworkState.iconCenterX = c.x;
        NetworkState.iconCenterY = c.y;
    }
    onXChanged: reportPos()
    onYChanged: reportPos()
    onWidthChanged: reportPos()
    Component.onCompleted: reportPos()
    Connections {
        target: NetworkState
        function onOpenChanged() { if (NetworkState.open) net.reportPos(); }
    }

    Rectangle {
        anchors.fill: parent
        radius: net.subRadius
        // Net.ready gates the 1-3s warm-up, where every device list is still empty.
        opacity: (!Net.ready || !net.fillVisible) ? 0.0 : (barWindow.showEthernet ? (barWindow.ethStatus === "Connected" ? 1.0 : 0.0) : (barWindow.isWifiOn ? 1.0 : 0.0))
        Behavior on opacity { NumberAnimation { duration: 300 } }
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: net.stateAccent }
            GradientStop { position: 1.0; color: net.accentHi }
        }
    }

    Row {
        id: netRow
        anchors.verticalCenter: parent.verticalCenter
        x: (parent.width - width) / 2
        spacing: net.isCompact ? barWindow.s(7) : barWindow.s(8)
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: barWindow.vpnActive ? "󰦝" : (barWindow.showEthernet ? "󰈀" : barWindow.wifiIcon)
            font.family: "Iosevka Nerd Font"; font.pixelSize: net.isCompact ? barWindow.s(15) : barWindow.s(16)
            color: barWindow.showEthernet ? (barWindow.ethStatus === "Connected" ? net.onColor : net.offColor) : (barWindow.isWifiOn ? net.onColor : net.offColor)
        }
        Text {
            id: netLabel
            anchors.verticalCenter: parent.verticalCenter
            text: barWindow.showEthernet ? barWindow.ethStatus : ((barWindow.isWifiOn ? (barWindow.wifiSsid !== "" ? barWindow.wifiSsid : "On") : "Off"))
            visible: net.labelShown
            font.family: Fonts.ui; font.pixelSize: net.isCompact ? barWindow.s(12) : barWindow.s(13); font.weight: Font.Black
            color: barWindow.showEthernet ? (barWindow.ethStatus === "Connected" ? net.onColor : net.offText) : (barWindow.isWifiOn ? net.onColor : net.offText)
            width: Math.min(implicitWidth, net.isCompact ? barWindow.s(96) : barWindow.s(100)); elide: Text.ElideRight
        }
    }
    MouseArea { id: netMouse; anchors.fill: parent; hoverEnabled: true; onClicked: { Sounds.playSfx("system/quick_click.wav"); NetworkState.toggle(); } }
}
