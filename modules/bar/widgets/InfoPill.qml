// Recording dot with elapsed time (our GSR recording, else any PipeWire screencast) and the
// quick-action timer; nothing on screen while neither runs. serpantinum v2's InfoWidget on our sources.
import "../../../services/audio"
import "../../../services/record"
import "../../../services/theme"
import "../../../services/timer"
import QtQuick

Rectangle {
    id: info
    required property var barWindow
    required property var mocha
    property bool vertical: false
    property bool placed: true
    property bool grouped: false
    property real targetX: 0
    property real targetY: 0
    property bool isHovered: infoMouse.containsMouse

    readonly property bool owned: RecordState.recording
    readonly property bool recording: owned || barWindow.isRecording
    readonly property bool paused: owned && RecordState.paused
    readonly property int recSeconds: owned ? RecordState.elapsed
                                     : (recording ? Math.max(0, Math.floor((barWindow.nowTick - barWindow.recStartEpoch) / 1000)) : 0)
    readonly property string recText: String(Math.floor(recSeconds / 60)).padStart(2, "0") + ":" + String(recSeconds % 60).padStart(2, "0")
    readonly property color recColor: paused ? mocha.yellow : mocha.red
    readonly property bool timerOn: TimerState.active
    readonly property color timerColor: mocha[TimerState.tone] !== undefined ? mocha[TimerState.tone] : mocha.blue
    readonly property bool hasContent: recording || timerOn

    readonly property real targetWidth: (placed && !vertical && hasContent) ? hRow.implicitWidth + barWindow.s(24) : 0
    readonly property real targetHeight: (placed && vertical && hasContent) ? vCol.implicitHeight + barWindow.s(20) : 0

    x: vertical ? Math.round((parent.width - width) / 2) : targetX
    y: vertical ? targetY : Math.round((parent.height - height) / 2)
    width: vertical ? (grouped ? barWindow.groupedThick : barWindow.pillThick) : targetWidth
    height: vertical ? targetHeight : (grouped ? barWindow.groupedThick : barWindow.pillThick)
    Behavior on x { enabled: barWindow.startupCascadeFinished && !info.vertical; NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
    Behavior on y { enabled: barWindow.startupCascadeFinished && info.vertical; NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
    Behavior on width { enabled: !info.vertical; NumberAnimation { duration: 400; easing.type: Easing.OutQuint } }
    Behavior on height { enabled: info.vertical; NumberAnimation { duration: 400; easing.type: Easing.OutQuint } }
    visible: placed && ((vertical ? height : width) > 0 || opacity > 0)
    clip: true

    color: grouped ? "transparent" : (isHovered ? Qt.rgba(mocha.surface1.r, mocha.surface1.g, mocha.surface1.b, 0.95) : barWindow.pillBg)
    radius: barWindow.pillRadius
    border.width: grouped ? 0 : 1
    border.color: Qt.rgba(mocha.text.r, mocha.text.g, mocha.text.b, isHovered ? 0.15 * barWindow.pillBorderAlpha : 0.05 * barWindow.pillBorderAlpha)
    Behavior on color { ColorAnimation { duration: 200 } }
    opacity: hasContent ? 1.0 : 0.0
    Behavior on opacity { NumberAnimation { duration: 300 } }

    MouseArea {
        id: infoMouse
        anchors.fill: parent
        hoverEnabled: true
        // A foreign screencast is only an indicator; our own recording is stoppable.
        acceptedButtons: info.owned ? (Qt.LeftButton | Qt.MiddleButton) : Qt.NoButton
        cursorShape: info.owned ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: mouse => {
            Sounds.playSfx("system/quick_click.wav");
            if (mouse.button === Qt.MiddleButton) RecordState.togglePause();
            else RecordState.stop();
        }
    }

    component RecDot : Rectangle {
        id: dot
        width: barWindow.s(10); height: width
        radius: (info.owned && info.isHovered) ? barWindow.s(2) : width / 2
        Behavior on radius { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        color: info.recColor
        Behavior on color { ColorAnimation { duration: 250 } }
        SequentialAnimation on opacity {
            running: info.recording && !info.isHovered && !info.paused
            loops: Animation.Infinite
            onRunningChanged: if (!running) dot.opacity = 1.0
            NumberAnimation { to: 0.3; duration: 600; easing.type: Easing.InOutSine }
            NumberAnimation { to: 1.0; duration: 600; easing.type: Easing.InOutSine }
        }
    }

    Row {
        id: hRow
        visible: !info.vertical
        anchors.centerIn: parent
        spacing: barWindow.s(12)
        Row {
            visible: info.recording
            spacing: barWindow.s(6)
            RecDot { anchors.verticalCenter: parent.verticalCenter }
            Text { anchors.verticalCenter: parent.verticalCenter; text: info.recText; font.family: Fonts.ui; font.pixelSize: barWindow.s(14); font.weight: Font.Bold; color: info.recColor; Behavior on color { ColorAnimation { duration: 250 } } }
        }
        Row {
            visible: info.timerOn
            spacing: barWindow.s(6)
            Text { anchors.verticalCenter: parent.verticalCenter; text: TimerState.icon; font.family: "Iosevka Nerd Font"; font.pixelSize: barWindow.s(15); color: info.timerColor; Behavior on color { ColorAnimation { duration: 250 } } }
            // Fonts.ui has no tabular figures, so a width that follows the digits
            // resizes the pill every tick. Pinned to the widest string of this length.
            Text {
                id: timerTxt
                anchors.verticalCenter: parent.verticalCenter
                text: TimerState.text
                width: Math.max(tmZero.width, tmEight.width)
                horizontalAlignment: Text.AlignHCenter
                font.family: Fonts.ui; font.pixelSize: barWindow.s(14); font.weight: Font.Bold
                color: info.timerColor
                Behavior on color { ColorAnimation { duration: 250 } }
                TextMetrics { id: tmZero; font: timerTxt.font; text: TimerState.text.replace(/[0-9]/g, "0") }
                TextMetrics { id: tmEight; font: timerTxt.font; text: TimerState.text.replace(/[0-9]/g, "8") }
            }
        }
    }

    Column {
        id: vCol
        visible: info.vertical
        anchors.centerIn: parent
        spacing: barWindow.s(6)
        Column {
            visible: info.recording
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: barWindow.s(2)
            RecDot { anchors.horizontalCenter: parent.horizontalCenter }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: String(Math.floor(info.recSeconds / 60)).padStart(2, "0"); font.family: Fonts.ui; font.pixelSize: barWindow.s(11); font.weight: Font.Bold; color: info.recColor; Behavior on color { ColorAnimation { duration: 250 } } }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: String(info.recSeconds % 60).padStart(2, "0"); font.family: Fonts.ui; font.pixelSize: barWindow.s(11); font.weight: Font.Bold; color: info.recColor; Behavior on color { ColorAnimation { duration: 250 } } }
        }
        Column {
            visible: info.timerOn
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: barWindow.s(2)
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: TimerState.icon; font.family: "Iosevka Nerd Font"; font.pixelSize: barWindow.s(15); color: info.timerColor }
            Text {
                id: timerMin
                anchors.horizontalCenter: parent.horizontalCenter
                text: TimerState.text.split(":").slice(-2)[0]
                width: Math.max(tmVZero.width, tmVEight.width)
                horizontalAlignment: Text.AlignHCenter
                font.family: Fonts.ui; font.pixelSize: barWindow.s(11); font.weight: Font.Bold; color: info.timerColor
                TextMetrics { id: tmVZero; font: timerMin.font; text: "00" }
                TextMetrics { id: tmVEight; font: timerMin.font; text: "88" }
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: TimerState.text.split(":").slice(-1)[0]
                width: timerMin.width
                horizontalAlignment: Text.AlignHCenter
                font.family: Fonts.ui; font.pixelSize: barWindow.s(11); font.weight: Font.Bold; color: info.timerColor
            }
        }
    }
}
