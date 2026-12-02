// Cava bars or a mirrored wave from the shared Visualizer reusable; a consumer only while
// placed, and cava itself only runs while something plays. serpantinum v2's VisFace.
import "../../../services/cava"
import "../../../services/reusables"
import "../../../services/settings"
import QtQuick

Rectangle {
    id: vis
    required property var barWindow
    required property var mocha
    property bool vertical: false
    property bool placed: true
    property bool grouped: false
    property real targetX: 0
    property real targetY: 0

    readonly property int barCount: {
        var def = vertical ? 12 : 16;
        var v = Number(ShellSettings.value("bar.visBarCount", def));
        return Math.max(4, Math.min(64, Math.round(isFinite(v) ? v : def)));
    }
    readonly property string visAlignment: "" + ShellSettings.value("bar.visAlignment", "center")
    readonly property string visAlign: (visAlignment === "top" || visAlignment === "left") ? "start"
                                     : ((visAlignment === "bottom" || visAlignment === "right") ? "end" : "center")
    readonly property bool visContinuous: ShellSettings.value("bar.visContinuous", false) === true
    readonly property int sampleCount: Math.max(16, Math.min(128, barCount * 2))

    property bool subscribed: false
    readonly property bool wantSubscribe: placed && showLayout
    onWantSubscribeChanged: updateSubscription()
    function updateSubscription() {
        if (wantSubscribe && !subscribed) { subscribed = true; Cava.registerConsumer(); }
        else if (!wantSubscribe && subscribed) { subscribed = false; Cava.unregisterConsumer(); }
    }
    Component.onCompleted: updateSubscription()
    Component.onDestruction: if (subscribed) { subscribed = false; Cava.unregisterConsumer(); }

    readonly property real barThickness: barWindow.s(vertical ? 3 : 5)
    readonly property real barSp: barWindow.s(vertical ? 3 : 4)
    readonly property real contentLength: barCount * barThickness + (barCount - 1) * barSp

    readonly property real targetWidth: (placed && !vertical) ? contentLength + barWindow.s(24) : 0
    readonly property real targetHeight: (placed && vertical) ? contentLength + barWindow.s(20) : 0

    x: vertical ? Math.round((parent.width - width) / 2) : targetX
    y: vertical ? targetY : Math.round((parent.height - height) / 2)
    width: vertical ? (grouped ? barWindow.groupedThick : barWindow.pillThick) : targetWidth
    height: vertical ? targetHeight : (grouped ? barWindow.groupedThick : barWindow.pillThick)
    Behavior on x { enabled: barWindow.startupCascadeFinished && !vis.vertical; NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
    Behavior on y { enabled: barWindow.startupCascadeFinished && vis.vertical; NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
    visible: placed && (vertical ? height : width) > 0
    clip: true

    color: grouped ? "transparent" : barWindow.pillBg
    radius: barWindow.pillRadius
    border.width: grouped ? 0 : 1
    border.color: Qt.rgba(mocha.text.r, mocha.text.g, mocha.text.b, 0.05 * barWindow.pillBorderAlpha)

    property bool showLayout: false
    Timer { running: barWindow.isStartupReady; interval: 100; onTriggered: vis.showLayout = true }
    opacity: showLayout ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }

    Visualizer {
        anchors.centerIn: parent
        // Off the bar, not the pill: a thinner grouped/distinct pill must not shorten the bars.
        width: vis.vertical ? Math.max(14, vis.barWindow.barHeight - vis.barWindow.s(8)) : vis.contentLength
        height: vis.vertical ? vis.contentLength : Math.max(14, vis.barWindow.barHeight - vis.barWindow.s(8))
        vertical: vis.vertical
        active: vis.subscribed
        continuous: vis.visContinuous
        alignment: vis.visAlign
        count: vis.visContinuous ? vis.sampleCount : vis.barCount
        color: vis.mocha.mauve

        // Bars: low frequencies first. Wave: low frequencies in the middle, mirrored
        mirrored: vis.visContinuous
        curve: vis.visContinuous ? 1.25 : 1.4
        interpolate: vis.visContinuous
        threshold: vis.visContinuous ? 0.03 : 0.04
        gamma: vis.visContinuous ? 1.15 : 1.25
        rise: vis.visContinuous ? 0.25 : 0.5
        fall: vis.visContinuous ? 0.12 : 0.5

        // Centred bars keep their old 0.65-of-the-pill reach; aligned to an edge they reach it.
        maxLength: vis.visContinuous ? ((vis.vertical ? width : height) - 2)
                 : (vis.visAlign === "center" ? 0.65 * vis.barWindow.barHeight
                                              : (vis.vertical ? width : height))
        spacing: vis.barSp
        minLength: vis.barWindow.s(4)
        opacityBase: 0.45
        opacityRange: 0.55
        opacity: vis.visContinuous ? 0.55 + Math.min(0.45, energy * 0.75) : 1.0
    }
}
