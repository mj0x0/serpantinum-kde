// Keyboard layout (KWin /Layouts); click cycles to the next one.
import "../../../services/settings"
import "../../../services/audio"
import "../../../services/theme"
import QtQuick
import Quickshell

StatusWidget {
    id: kb
    // Not the label's `visible`: that getter is effective, so it loops back through width.
    readonly property bool labelShown: !kb.vertical && kb.showLayout
    subWidth: labelShown ? kbRow.implicitWidth + (kb.isCompact ? barWindow.s(22) : barWindow.s(24)) : kb.cell
    readonly property bool showLayout: ShellSettings.value("bar.kbShowLayout", true) !== false
    hovered: kbMouse.containsMouse

    Row {
        id: kbRow
        anchors.verticalCenter: parent.verticalCenter
        x: (parent.width - width) / 2
        spacing: kb.isCompact ? barWindow.s(7) : barWindow.s(8)
        Text { anchors.verticalCenter: parent.verticalCenter; text: "󰌌"; font.family: "Iosevka Nerd Font"; font.pixelSize: kb.isCompact ? barWindow.s(15) : barWindow.s(16); color: kb.hovered ? mocha.text : mocha.overlay2 }
        Text { id: kbLabel; visible: kb.labelShown; anchors.verticalCenter: parent.verticalCenter; text: barWindow.kbLayout; font.family: Fonts.ui; font.pixelSize: kb.isCompact ? barWindow.s(12) : barWindow.s(13); font.weight: Font.Black; color: mocha.text }
    }
    MouseArea {
        id: kbMouse
        anchors.fill: parent
        hoverEnabled: true
        onClicked: { Sounds.playSfx("system/quick_click.wav"); Quickshell.execDetached(["gdbus", "call", "--session", "-d", "org.kde.KWin", "-o", "/Layouts", "-m", "org.kde.KeyboardLayouts.switchToNextLayout"]) }
    }
}
