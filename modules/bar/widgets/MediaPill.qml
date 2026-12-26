// Now-playing pill: v2's media face as classic / ambient / mini, plus the side-bar body.
import "../../../services/audio"
import "../../miniplayer"
import "../../music"
import "../../../services/reusables"
import "../../../services/settings"
import "../../../services/shims"
import "../../../services/theme"
import QtQuick
import QtQuick.Effects
import Quickshell

Rectangle {
    id: mediaBox
    required property var barWindow
    required property var mocha
    color: grouped ? "transparent" : barWindow.pillBg
    radius: barWindow.pillRadius; border.width: grouped ? 0 : 1; border.color: Qt.rgba(mocha.text.r, mocha.text.g, mocha.text.b, 0.05 * barWindow.pillBorderAlpha)
    property bool vertical: false
    property bool shown: true
    property bool placed: true
    property bool grouped: false
    property real targetX: 0
    property real targetY: 0

    // A settings tile hands us a plain object of bare upstream keys to render a style
    // the live bar is not using; its presence is also what marks this pill a preview.
    property var previewOverrides: null
    readonly property bool isPreview: previewOverrides !== null

    function s(v) { return barWindow.s(v); }

    function readSetting(key, fallback) {
        let v = (previewOverrides && previewOverrides[key] !== undefined)
            ? previewOverrides[key]
            : ShellSettings.value("bar." + key, fallback);
        return (v === undefined || v === null) ? fallback : v;
    }

    // --- knobs -------------------------------------------------------------
    // Resolved at read time: bar.media.style is the pre-port key and still wins when the new one is absent.
    readonly property string mediaStyle: {
        let v = readSetting("mediaStyle", "");
        if (typeof v === "string" && v !== "") return v;
        let old = String(ShellSettings.value("bar.media.style", "classic"));
        return old === "full" ? "classic" : old;
    }
    readonly property bool isAmbient: mediaStyle === "ambient"
    readonly property bool showArtBackground: isAmbient
    readonly property bool isMini: mediaStyle === "mini"
    readonly property string infoMode: String(readSetting("mediaInfoMode", "duration"))
    readonly property int configuredWidth: {
        let v = Number(readSetting("mediaWidth", 120));
        return isFinite(v) ? Math.max(80, Math.min(300, Math.round(v))) : 120;
    }
    readonly property bool showControls: Boolean(readSetting("mediaShowControls", true))
    readonly property bool hideWhenIdle: Boolean(readSetting("mediaHideWhenIdle", false))
    readonly property bool idleHidden: hideWhenIdle && !isPreview && !barWindow.isMediaActive
    readonly property bool iconSetting: Boolean(readSetting("mediaShowIcon", true))
    // A side bar with the buttons off keeps the thumbnail whatever the setting says.
    readonly property bool showIcon: vertical ? (iconSetting || !showControls) : iconSetting
    readonly property bool showRemaining: String(readSetting("mediaTimeMode", "elapsed")) === "remaining"
    readonly property bool miniShowTime: Boolean(readSetting("mediaShowTime", true))
    readonly property bool miniShowThumb: !miniShowTime || iconSetting
    // "" is the accent card's unset sentinel, and an unknown role falls back the same way.
    readonly property string miniAccentName: "" + readSetting("mediaAccent", "mauve")
    readonly property color miniAccent: mocha[miniAccentName] !== undefined ? mocha[miniAccentName] : mocha.mauve

    readonly property string softEdgeShader:
        "file://" + ("" + Quickshell.shellDir).replace(/^file:\/\//, "")
        + "/assets/shaders/effects/soft_edge_mask.frag.qsb"

    // --- media data --------------------------------------------------------
    readonly property bool isPlaying: isPreview || barWindow.musicData.status === "Playing"
    readonly property string rawArtUrl: barWindow.displayArtUrl || ""
    readonly property string artUrl: (isPreview || !rawArtUrl) ? ""
        : (rawArtUrl.startsWith("file://") || rawArtUrl.startsWith("http")) ? rawArtUrl : "file://" + rawArtUrl
    readonly property bool hasArt: !isPreview && barWindow.isMediaActive && artUrl !== ""
    readonly property string ambientArtUrl: barWindow.isMediaActive ? artUrl : ""
    readonly property real trackPosition: Number(barWindow.musicData.position || 0)
    readonly property real trackLength: Number(barWindow.musicData.length || 0)

    readonly property string miniTimeText: {
        if (isPreview) return showRemaining ? "-02:18" : "01:24";
        if (!barWindow.isMediaActive) return "--:--";
        if (showRemaining && trackLength > 0) return "-" + barWindow.mmss(trackLength - trackPosition);
        return barWindow.mmss(trackPosition);
    }

    // Every digit masked to "0": the pill must not jitter as the clock runs.
    TextMetrics {
        id: miniTimeMetrics
        font.family: Fonts.ui
        font.weight: Font.Bold
        font.pixelSize: mediaBox.miniFontSize
        text: mediaBox.miniTimeText.replace(/[0-9]/g, "0")
    }

    // --- metrics -----------------------------------------------------------
    readonly property real colWidth: s(configuredWidth)
    readonly property real innerSpacing: s(8)
    readonly property real btnSpacing: s(4)
    readonly property real sidePadding: s(8)
    readonly property real thumbSize: s(28)
    readonly property real thumbRadius: s(10)
    readonly property real infoGap: s(10)
    readonly property real btnSize: s(30)

    readonly property real miniPillThickness: s(30)
    readonly property real miniPillRadius: Math.max(0, barWindow.pillRadius - s(2))
    readonly property real miniThumbSize: s(22)
    readonly property real miniThumbInset: (miniPillThickness - miniThumbSize) / 2
    readonly property real miniGap: s(vertical ? 3 : 6)
    readonly property real miniFontSize: s(vertical ? 9 : 12)
    readonly property real miniTextPad: s(10)
    readonly property real miniLeadPad: miniShowThumb ? miniThumbInset : miniTextPad
    readonly property real miniPillLength: {
        let both = miniShowThumb && miniShowTime;
        let thumb = miniShowThumb ? miniThumbSize : 0;
        let gap = both ? miniGap : 0;
        if (vertical) {
            let text = miniShowTime ? miniTimeMetrics.height : 0;
            return Math.max(miniPillThickness, miniThumbInset * 2 + thumb + gap + text);
        }
        let tail = miniShowTime ? Math.ceil(miniTimeMetrics.width) + miniTextPad : miniThumbInset;
        return miniLeadPad + thumb + gap + tail;
    }

    readonly property real baseHeight: {
        let h = s(9);
        if (showIcon) h += s(28);
        if (showIcon && showControls) h += s(5);
        if (showControls) h += s(80) + s(8);
        return h;
    }

    // Squeeze support: the title/time column has a FIXED width, so dropping it
    // frees a known amount and the bar's fit maths stays loop-free.
    property bool compact: false
    // Hiding the column removes its own width AND whichever Row spacing preceded it.
    readonly property real compactSaving: shown && !idleHidden && !vertical && !isMini
        ? colWidth + (showIcon ? infoGap : (showControls ? innerSpacing : 0)) : 0
    // Summed from the knobs, never from a laid-out child, so it cannot depend on
    // `compact` (that dependency is a binding loop through the bar's fit maths).
    readonly property real naturalWidth: !(shown && !idleHidden) ? 0
        : isMini ? miniPillLength + s(10)
        : sidePadding * 2 + (showIcon ? thumbSize + infoGap : 0) + colWidth
          + (showControls ? btnSize * 3 + btnSpacing * 2 + innerSpacing : 0)

    readonly property bool hasContent: shown && placed && !idleHidden
    // Non-animated size for the placement engine; `width` animates toward it.
    readonly property real targetWidth: (hasContent && !vertical) ? naturalWidth - (compact ? compactSaving : 0) : 0
    readonly property real targetHeight: !(hasContent && vertical) ? 0
        : isMini ? miniPillLength + s(10) : baseHeight
    y: vertical ? targetY : Math.round((parent.height - height) / 2)
    height: vertical ? targetHeight : (grouped ? barWindow.groupedThick : barWindow.pillThick)
    Behavior on height { NumberAnimation { duration: 400; easing.type: Easing.OutQuint } }
    clip: true

    width: vertical ? (grouped ? barWindow.groupedThick : barWindow.pillThick) : targetWidth
    Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutQuint } }
    x: vertical ? Math.round((parent.width - width) / 2) : targetX
    Behavior on x { enabled: barWindow.startupCascadeFinished && !mediaBox.vertical; NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
    Behavior on y { enabled: barWindow.startupCascadeFinished && mediaBox.vertical; NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }

    visible: shown && placed && ((vertical ? height : width) > 0 || opacity > 0)
    opacity: idleHidden ? 0.0 : 1.0
    Behavior on opacity { NumberAnimation { duration: 400 } }

    function control(cmd) {
        if (isPreview) return;
        Quickshell.execDetached(["bash", barWindow.shellPath + "/helpers/player_control.sh", cmd, "", "", barWindow.musicData.playerName || ""]);
        barWindow.refreshMusic();
    }
    function popoutAnchor() { return mediaBox.mapToItem(null, mediaBox.width / 2, mediaBox.height / 2); }

    function reportPos() {
        if (isPreview) return;
        var c = mediaBox.popoutAnchor();
        MusicState.iconCenterX = c.x;
        MusicState.iconCenterY = c.y;
    }
    onXChanged: reportPos()
    onYChanged: reportPos()
    onWidthChanged: reportPos()
    onHeightChanged: reportPos()
    Component.onCompleted: reportPos()
    Connections {
        target: MusicState
        function onOpenChanged() { if (MusicState.open) mediaBox.reportPos(); }
    }
    onHasContentChanged: if (!hasContent && !isPreview) MiniPlayerState.leave()

    // --- ambient background ------------------------------------------------
    Item {
        id: ambientBackground
        anchors.fill: parent
        readonly property bool artReady: mediaBox.ambientArtUrl !== "" && ambientArt.status === Image.Ready
        readonly property bool shown: mediaBox.showArtBackground && (mediaBox.isPreview || artReady)
        opacity: shown ? 1.0 : 0.0
        visible: opacity > 0 && width > 0 && height > 0

        Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }

        layer.enabled: visible
        layer.effect: ShaderEffect {
            property vector2d itemSize: Qt.vector2d(width, height)
            property vector2d feather: mediaBox.vertical
                ? Qt.vector2d(0, Math.min(height * 0.5, width))
                : Qt.vector2d(Math.min(width * 0.5, height), 0)
            fragmentShader: mediaBox.softEdgeShader
        }

        Item {
            id: ambientSource
            anchors.fill: parent
            anchors.margins: -mediaBox.s(16)

            layer.enabled: ambientBackground.visible
            layer.effect: MultiEffect {
                autoPaddingEnabled: false
                blurEnabled: true
                blur: 1.0
                blurMax: 16
            }

            Rectangle {
                anchors.fill: parent
                visible: mediaBox.isPreview
                gradient: Gradient {
                    orientation: mediaBox.vertical ? Gradient.Vertical : Gradient.Horizontal
                    GradientStop { position: 0.0; color: mediaBox.mocha.mauve }
                    GradientStop { position: 1.0; color: mediaBox.mocha.blue }
                }
            }

            Image {
                id: ambientArt
                anchors.centerIn: parent
                width: mediaBox.vertical ? parent.width : parent.width * 0.8
                height: mediaBox.vertical ? parent.height * 0.8 : parent.height
                source: mediaBox.showArtBackground ? mediaBox.ambientArtUrl : ""
                sourceSize: Qt.size(256, 256)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }

            // The art stops 20% short of the long axis; these stretch its end pixels
            // over the rest so the blur pulls in colour instead of transparency.
            ShaderEffectSource {
                anchors.left: parent.left
                anchors.top: parent.top
                width: mediaBox.vertical ? parent.width : ambientArt.x + 1
                height: mediaBox.vertical ? ambientArt.y + 1 : parent.height
                sourceItem: ambientArt
                sourceRect: mediaBox.vertical ? Qt.rect(0, 0, ambientArt.width, 1) : Qt.rect(0, 0, 1, ambientArt.height)
            }

            ShaderEffectSource {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                width: mediaBox.vertical ? parent.width : ambientArt.x + 1
                height: mediaBox.vertical ? ambientArt.y + 1 : parent.height
                sourceItem: ambientArt
                sourceRect: mediaBox.vertical ? Qt.rect(0, ambientArt.height - 1, ambientArt.width, 1) : Qt.rect(ambientArt.width - 1, 0, 1, ambientArt.height)
            }
        }

        Rectangle {
            anchors.fill: parent
            color: mediaBox.mocha.base
            opacity: 0.52
        }
    }

    Loader {
        anchors.fill: parent
        // One switch kills hover and clicks for the whole body in a settings tile.
        enabled: !mediaBox.isPreview
        sourceComponent: mediaBox.isMini ? miniBody : (mediaBox.vertical ? verticalBody : horizontalBody)
    }

    // --- classic / ambient, top and bottom bars ----------------------------
    Component {
        id: horizontalBody

        Item {
            Item {
                id: mediaLayoutContainer
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: mediaBox.sidePadding
                anchors.right: parent.right
                anchors.rightMargin: mediaBox.sidePadding
                height: parent.height
                clip: true

                Row {
                    id: innerMediaLayout
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: mediaBox.innerSpacing

                    MouseArea {
                        id: mediaInfoMouse
                        // Drops out of the Row entirely when the squeeze leaves it empty.
                        visible: mediaBox.showIcon || !mediaBox.compact
                        width: infoLayout.implicitWidth
                        height: mediaLayoutContainer.height
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { Sounds.playSfx("system/quick_click.wav"); MusicState.toggle(); }

                        Row {
                            id: infoLayout
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: mediaBox.infoGap
                            transformOrigin: Item.Left

                            scale: mediaInfoMouse.containsMouse ? 1.01 : 1.0
                            Behavior on scale { NumberAnimation { duration: 250; easing.type: Easing.OutExpo } }

                            Rectangle {
                                id: mediaThumbBox
                                visible: mediaBox.showIcon
                                width: mediaBox.thumbSize
                                height: mediaBox.thumbSize
                                radius: mediaBox.thumbRadius
                                color: mediaThumbGlass.active ? "transparent" : mediaBox.mocha.surface1
                                clip: !mediaThumbGlass.active
                                anchors.verticalCenter: parent.verticalCenter

                                GlassFill {
                                    id: mediaThumbGlass
                                    anchors.fill: parent
                                    radius: parent.radius
                                    tintColor: mediaBox.mocha.surface1
                                    tintAmount: 0.3
                                }

                                Text {
                                    anchors.centerIn: parent
                                    text: "󰎈"
                                    font.family: Fonts.icons
                                    font.pixelSize: mediaBox.s(14)
                                    color: mediaBox.mocha.subtext0
                                    visible: !mediaBox.hasArt
                                }

                                Image {
                                    id: mediaArtImg
                                    anchors.fill: parent
                                    source: mediaBox.hasArt ? mediaBox.artUrl : ""
                                    sourceSize: Qt.size(128, 128)
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    visible: false
                                }

                                MultiEffect {
                                    anchors.fill: mediaArtImg
                                    source: mediaArtImg
                                    maskEnabled: true
                                    maskSource: mediaArtMask
                                    maskThresholdMin: 0.5
                                    maskSpreadAtMin: 1.0
                                    visible: mediaBox.hasArt && mediaArtImg.status === Image.Ready
                                }

                                Item {
                                    id: mediaArtMask
                                    anchors.fill: parent
                                    layer.enabled: true
                                    visible: false

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: mediaThumbBox.radius
                                        color: "black"
                                    }
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    radius: parent.radius
                                    color: mediaBox.mocha.surface0
                                    opacity: 0.15
                                    visible: mediaBox.hasArt && mediaArtImg.status === Image.Ready
                                }
                            }

                            Column {
                                spacing: -2
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !mediaBox.compact
                                width: mediaBox.colWidth

                                Text {
                                    text: mediaBox.isPreview ? "Song title"
                                        : (mediaBox.barWindow.isMediaActive ? mediaBox.barWindow.displayTitle : "Nothing is playing")
                                    font.family: Fonts.ui
                                    font.weight: Font.Black
                                    font.pixelSize: mediaBox.s(12)
                                    color: mediaBox.mocha.text
                                    width: parent.width
                                    elide: Text.ElideRight
                                }

                                Text {
                                    text: mediaBox.infoMode === "author"
                                        ? (mediaBox.isPreview ? "Song author" : (mediaBox.barWindow.musicData.artist || ""))
                                        : (mediaBox.isPreview ? "01:24 / 03:42" : mediaBox.barWindow.displayTime)
                                    font.family: Fonts.ui
                                    font.weight: Font.Black
                                    font.pixelSize: mediaBox.s(10)
                                    color: mediaBox.mocha.subtext0
                                    width: parent.width
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }

                    Row {
                        id: controlsRow
                        visible: mediaBox.showControls
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: mediaBox.btnSpacing

                        IconButton {
                            size: mediaBox.btnSize
                            cornerRadius: mediaBox.s(10)
                            buttonIcon: "󰒮"
                            iconFontSize: mediaBox.s(8)
                            accentColor: mediaBox.mocha.surface0
                            textColor: isHoveredOrHighlighted ? mediaBox.mocha.text : mediaBox.mocha.overlay2
                            clickSound: "system/quick_click.wav"
                            anchors.verticalCenter: parent.verticalCenter
                            onClicked: mediaBox.control("prev")
                        }

                        IconButton {
                            size: mediaBox.btnSize
                            cornerRadius: mediaBox.s(10)
                            buttonIcon: mediaBox.isPlaying ? "󰏤" : "󰐊"
                            iconFontSize: mediaBox.s(10)
                            accentColor: mediaBox.mocha.surface0
                            textColor: isHoveredOrHighlighted ? mediaBox.mocha.green : mediaBox.mocha.text
                            clickSound: "system/quick_click.wav"
                            anchors.verticalCenter: parent.verticalCenter
                            onClicked: mediaBox.control("play-pause")
                        }

                        IconButton {
                            size: mediaBox.btnSize
                            cornerRadius: mediaBox.s(10)
                            buttonIcon: "󰒭"
                            iconFontSize: mediaBox.s(8)
                            accentColor: mediaBox.mocha.surface0
                            textColor: isHoveredOrHighlighted ? mediaBox.mocha.text : mediaBox.mocha.overlay2
                            clickSound: "system/quick_click.wav"
                            anchors.verticalCenter: parent.verticalCenter
                            onClicked: mediaBox.control("next")
                        }
                    }
                }
            }
        }
    }

    // --- classic / ambient, side bars --------------------------------------
    Component {
        id: verticalBody

        Item {
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: {
                    let pt = mediaBox.popoutAnchor();
                    MiniPlayerState.enter(pt.x, pt.y, mediaBox.barWindow.screen);
                }
                onExited: MiniPlayerState.leave()
                onClicked: {
                    let pt = mediaBox.popoutAnchor();
                    MiniPlayerState.toggle(pt.x, pt.y, mediaBox.barWindow.screen);
                }
            }

            Column {
                anchors.centerIn: parent
                spacing: mediaBox.s(5)

                Rectangle {
                    id: thumbBox
                    visible: mediaBox.showIcon
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: mediaBox.s(28)
                    height: mediaBox.s(28)
                    radius: mediaBox.s(8)
                    color: sideThumbGlass.active ? "transparent" : mediaBox.mocha.surface1
                    clip: !sideThumbGlass.active

                    GlassFill {
                        id: sideThumbGlass
                        anchors.fill: parent
                        radius: parent.radius
                        tintColor: mediaBox.mocha.surface1
                        tintAmount: 0.3
                    }

                    Text {
                        anchors.centerIn: parent
                        text: "󰎈"
                        font.family: Fonts.icons
                        font.pixelSize: mediaBox.s(13)
                        color: mediaBox.mocha.subtext0
                        visible: !mediaBox.hasArt
                    }

                    Image {
                        id: sideArtImg
                        anchors.fill: parent
                        source: mediaBox.hasArt ? mediaBox.artUrl : ""
                        sourceSize: Qt.size(128, 128)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        visible: false
                    }

                    MultiEffect {
                        anchors.fill: sideArtImg
                        source: sideArtImg
                        maskEnabled: true
                        maskSource: sideArtMask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
                        visible: mediaBox.hasArt && sideArtImg.status === Image.Ready
                    }

                    Item {
                        id: sideArtMask
                        anchors.fill: parent
                        layer.enabled: true
                        visible: false

                        Rectangle {
                            anchors.fill: parent
                            radius: thumbBox.radius
                            color: "black"
                        }
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: parent.radius
                        color: mediaBox.mocha.surface0
                        opacity: 0.15
                        visible: mediaBox.hasArt && sideArtImg.status === Image.Ready
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { Sounds.playSfx("system/quick_click.wav"); MusicState.toggle(); }
                    }
                }

                Column {
                    visible: mediaBox.showControls
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: mediaBox.s(4)

                    IconButton {
                        size: mediaBox.s(26)
                        cornerRadius: mediaBox.s(8)
                        buttonIcon: "󰒮"
                        iconFontSize: mediaBox.s(7)
                        accentColor: mediaBox.mocha.surface0
                        textColor: isHoveredOrHighlighted ? mediaBox.mocha.text : mediaBox.mocha.overlay2
                        clickSound: "system/quick_click.wav"
                        anchors.horizontalCenter: parent.horizontalCenter
                        onClicked: mediaBox.control("prev")
                    }

                    IconButton {
                        size: mediaBox.s(28)
                        cornerRadius: mediaBox.s(8)
                        buttonIcon: mediaBox.isPlaying ? "󰏤" : "󰐊"
                        iconFontSize: mediaBox.s(9)
                        accentColor: mediaBox.mocha.surface0
                        textColor: isHoveredOrHighlighted ? mediaBox.mocha.green : mediaBox.mocha.text
                        clickSound: "system/quick_click.wav"
                        anchors.horizontalCenter: parent.horizontalCenter
                        onClicked: mediaBox.control("play-pause")
                    }

                    IconButton {
                        size: mediaBox.s(26)
                        cornerRadius: mediaBox.s(8)
                        buttonIcon: "󰒭"
                        iconFontSize: mediaBox.s(7)
                        accentColor: mediaBox.mocha.surface0
                        textColor: isHoveredOrHighlighted ? mediaBox.mocha.text : mediaBox.mocha.overlay2
                        clickSound: "system/quick_click.wav"
                        anchors.horizontalCenter: parent.horizontalCenter
                        onClicked: mediaBox.control("next")
                    }
                }
            }
        }
    }

    // --- mini: album art and the clock on an accent pill --------------------
    Component {
        id: miniBody

        Item {
            ClickButton {
                id: miniPill
                anchors.centerIn: parent
                width: mediaBox.vertical ? mediaBox.miniPillThickness : mediaBox.miniPillLength
                height: mediaBox.vertical ? mediaBox.miniPillLength : mediaBox.miniPillThickness
                cornerRadius: mediaBox.miniPillRadius
                horizontalPadding: 0
                accentColor: mediaBox.miniAccent
                textColor: mediaBox.mocha.base
                clickSound: "system/quick_click.wav"

                onIsHoveredOrHighlightedChanged: {
                    if (!mediaBox.vertical) return;
                    if (isHoveredOrHighlighted) {
                        let pt = mediaBox.popoutAnchor();
                        MiniPlayerState.enter(pt.x, pt.y, mediaBox.barWindow.screen);
                    } else {
                        MiniPlayerState.leave();
                    }
                }

                onClicked: {
                    if (!mediaBox.vertical) {
                        MusicState.toggle();
                        return;
                    }
                    let pt = mediaBox.popoutAnchor();
                    MiniPlayerState.toggle(pt.x, pt.y, mediaBox.barWindow.screen);
                }

                Grid {
                    x: mediaBox.vertical ? (parent.width - width) / 2 : mediaBox.miniLeadPad
                    y: (parent.height - height) / 2
                    columns: mediaBox.vertical ? 1 : 2
                    columnSpacing: mediaBox.miniGap
                    rowSpacing: mediaBox.miniGap
                    horizontalItemAlignment: Grid.AlignHCenter
                    verticalItemAlignment: Grid.AlignVCenter

                    Rectangle {
                        id: miniThumb
                        visible: mediaBox.miniShowThumb
                        width: mediaBox.miniThumbSize
                        height: mediaBox.miniThumbSize
                        radius: Math.max(mediaBox.s(4), mediaBox.miniPillRadius - mediaBox.miniThumbInset)
                        color: Qt.alpha(mediaBox.mocha.crust, 0.18)

                        Text {
                            anchors.centerIn: parent
                            text: "󰎈"
                            font.family: Fonts.icons
                            font.pixelSize: mediaBox.s(12)
                            color: miniPill.textColor
                            visible: !miniArtEffect.visible
                        }

                        Image {
                            id: miniArtImg
                            anchors.fill: parent
                            source: mediaBox.ambientArtUrl
                            sourceSize: Qt.size(128, 128)
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            visible: false
                        }

                        MultiEffect {
                            id: miniArtEffect
                            anchors.fill: miniArtImg
                            source: miniArtImg
                            maskEnabled: true
                            maskSource: miniArtMask
                            maskThresholdMin: 0.5
                            maskSpreadAtMin: 1.0
                            visible: mediaBox.ambientArtUrl !== "" && miniArtImg.status === Image.Ready
                        }

                        Item {
                            id: miniArtMask
                            anchors.fill: parent
                            layer.enabled: true
                            visible: false

                            Rectangle {
                                anchors.fill: parent
                                radius: miniThumb.radius
                                color: "black"
                            }
                        }
                    }

                    Text {
                        visible: mediaBox.miniShowTime
                        width: mediaBox.vertical ? Math.min(Math.ceil(miniTimeMetrics.width), miniPill.width - mediaBox.s(4)) : Math.ceil(miniTimeMetrics.width)
                        text: mediaBox.miniTimeText
                        font.family: Fonts.ui
                        font.weight: Font.Bold
                        font.pixelSize: mediaBox.miniFontSize
                        fontSizeMode: Text.HorizontalFit
                        minimumPixelSize: mediaBox.s(6)
                        horizontalAlignment: Text.AlignHCenter
                        color: miniPill.textColor
                    }
                }
            }
        }
    }
}
