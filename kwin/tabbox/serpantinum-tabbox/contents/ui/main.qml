// Serpantinum task switcher. An image-like card takes a ring, not an accent fill.
import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.kwin as KWin

KWin.TabBoxSwitcher {
    id: tabBox

    // KWin destroys the window on every hide, so the palette is re-read per show.
    Instantiator {
        active: tabBox.visible

        delegate: Window {
            id: wnd

            flags: Qt.ToolTip | Qt.FramelessWindowHint | Qt.BypassWindowManagerHint
            color: "transparent"
            visible: true

            // --- geometry, all derived from the screen and the window count ---------
            readonly property rect geo: tabBox.screenGeometry
            readonly property real screenW: geo.width > 0 ? geo.width : 1920
            readonly property real screenH: geo.height > 0 ? geo.height : 1080
            readonly property real screenAspect: screenW / screenH

            readonly property int pad: 14
            readonly property int gap: 8
            readonly property int captionH: 20
            // Room for the intro overshoot. KWin closes us on a press outside the window.
            readonly property int margin: 12

            // --- the bar, when the shell published one we may rest on -----------------
            // One sizing pass, run for both modes: the attached one decides whether we may
            // attach at all, which the real sizing then depends on.
            function measure(att) {
                const sl = att ? Math.round(bar.slab) : 0;
                const vert = bar.isVertical;
                const mw = Math.round((screenW - (att && vert ? sl : 0)) * 0.9);
                const mh = Math.round((screenH - (att && !vert ? sl : 0)) * 0.7);
                const h0 = Math.max(96, Math.min(att ? 160 : 224, Math.round(screenH * (att ? 0.16 : 0.20))));
                const w0 = Math.max(120, Math.min(att ? 320 : 400, Math.round(h0 * screenAspect)));
                const n = Math.max(1, strip.count);
                const room = mw - pad * 2 - n * 12 - (n - 1) * gap;
                const k0 = room / (n * w0);
                const k = k0 >= 1 ? 1 : Math.max(0.55, k0);
                const tw = Math.floor(w0 * k), th = Math.floor(h0 * k);
                const cw = tw + 12, ch = th + captionH + 16;
                const sw = strip.count > 0 ? strip.count * cw + (strip.count - 1) * gap : 0;
                return {
                    thumbW: tw, thumbH: th, cardW: cw, cardH: ch, stripW: sw,
                    bodyW: Math.max(260, Math.min(mw, sw + pad * 2)),
                    bodyH: strip.count > 0 ? Math.min(mh, ch + pad * 2) : 60
                };
            }
            // Attached only while the card still fits between the slab's rounded ends; past
            // that it would hang off both of them, so it goes back to the middle of the screen.
            readonly property bool fitsBar: {
                if (!bar.attached || !bar.hasSpan)
                    return false;
                const m = measure(true);
                const size = bar.isVertical ? m.bodyH : m.bodyW;
                return size <= bar.spanEnd - bar.spanStart;
            }
            readonly property var lay: measure(fitsBar)

            readonly property string edge: fitsBar ? bar.position : ""
            readonly property int slab: fitsBar ? Math.round(bar.slab) : 0
            // No gutter on the attached edge: it would be a transparent strip over the bar.
            readonly property int gTop: edge === "top" ? 0 : margin
            readonly property int gBottom: edge === "bottom" ? 0 : margin
            readonly property int gLeft: edge === "left" ? 0 : margin
            readonly property int gRight: edge === "right" ? 0 : margin

            readonly property int thumbW: lay.thumbW
            readonly property int thumbH: lay.thumbH
            readonly property int cardW: lay.cardW
            readonly property int cardH: lay.cardH
            readonly property int stripW: lay.stripW
            readonly property int bodyW: lay.bodyW
            readonly property int bodyH: lay.bodyH
            // bodyW has a 260 floor, so a short strip would otherwise hug the left edge.
            readonly property real stripX: Math.max(0, (bodyW - pad * 2 - stripW) / 2)

            width: bodyW + gLeft + gRight
            height: bodyH + gTop + gBottom

            // services/layout/SurfaceRegistry.qml:78-95, verbatim: pulled inside the slab's
            // span when it fits with a fillet each end, snapped to an end it nearly reaches.
            function fitToBar(pos, size, extent, edgeMargin, endR, cornerR) {
                const lo = edgeMargin, hi = Math.max(lo, extent - size - edgeMargin);
                if (!bar.hasSpan)
                    return Math.max(lo, Math.min(hi, pos));
                const inset = endR + cornerR;
                if (cornerR > 0.5 && size <= bar.spanEnd - bar.spanStart - 2 * inset)
                    return Math.max(bar.spanStart + inset, Math.min(bar.spanEnd - inset - size, pos));
                let p = pos;
                if (p + size > bar.spanEnd - endR && p + size < bar.spanEnd) p = bar.spanEnd - size;
                if (p > bar.spanStart && p < bar.spanStart + endR) p = bar.spanStart;
                return Math.max(lo, Math.min(hi, p));
            }

            readonly property bool alongVertical: edge === "left" || edge === "right"
            readonly property int alongSize: alongVertical ? bodyH : bodyW
            readonly property int alongGutter: alongVertical ? gTop : gLeft
            readonly property real alongExtent: alongVertical ? screenH : screenW
            // The card's own position along the bar, not the window's: the gutter is transparent.
            readonly property real cardAlong: edge === ""
                ? Math.round((alongExtent - alongSize) / 2)
                : Math.round(fitToBar(Math.round((alongExtent - alongSize) / 2), alongSize,
                                      alongExtent, alongGutter, bar.endRadius, theme.chassis(24)))
            readonly property bool flatStart: edge !== "" && bar.hasSpan
                && cardAlong >= bar.spanStart - 0.5 && cardAlong <= bar.spanEnd + 0.5
            readonly property bool flatEnd: edge !== "" && bar.hasSpan
                && cardAlong + alongSize >= bar.spanStart - 0.5
                && cardAlong + alongSize <= bar.spanEnd + 0.5

            x: edge === "left" ? geo.x + slab
             : edge === "right" ? geo.x + screenW - slab - width
             : edge === "" ? Math.round(geo.x + (screenW - width) / 2)
             : geo.x + cardAlong - gLeft
            y: edge === "top" ? geo.y + slab
             : edge === "bottom" ? geo.y + screenH - slab - height
             : edge === "" ? Math.round(geo.y + (screenH - height) / 2)
             : geo.y + cardAlong - gTop

            // Animations, and the hover takeover, stay off until the card has opened.
            property bool settled: false
            property point lastHover: Qt.point(-1, -1)

            function step(by) {
                const n = strip.count;
                if (n <= 0)
                    return;
                const cur = tabBox.currentIndex < 0 ? 0 : tabBox.currentIndex;
                tabBox.currentIndex = (cur + by + n) % n;
            }

            function ensureVisible(raw) {
                const cap = Math.max(0, flick.contentWidth - flick.width);
                if (raw < 0 || strip.count <= 0) {
                    flick.contentX = 0;
                    return;
                }
                const i = Math.min(raw, strip.count - 1);
                const left = i * (cardW + gap);
                const right = left + cardW;
                const limit = cap;
                let cx = flick.contentX;
                if (right + gap > cx + flick.width)
                    cx = right + gap - flick.width;
                else if (left - gap < cx)
                    cx = left - gap;
                flick.contentX = Math.max(0, Math.min(cx, limit));
            }

            Connections {
                target: tabBox
                function onCurrentIndexChanged() { wnd.ensureVisible(tabBox.currentIndex); }
            }
            // KWin has usually already picked the second window by the time we are built.
            Component.onCompleted: Qt.callLater(() => wnd.ensureVisible(tabBox.currentIndex))

            ShellTheme { id: theme }
            BarFacts { id: bar; geo: wnd.geo }

            // Only the outer item keeps focus across repeat invocations.
            Item {
                id: keyScope
                anchors.fill: parent
                focus: true

                // Escape is handled by KWin and never arrives here.
                Keys.onPressed: event => {
                    const n = strip.count;
                    if (n <= 0)
                        return;
                    if (event.key === Qt.Key_Left || event.key === Qt.Key_Up) {
                        wnd.step(-1);
                    } else if (event.key === Qt.Key_Right || event.key === Qt.Key_Down) {
                        wnd.step(1);
                    } else if (event.key === Qt.Key_Home) {
                        tabBox.currentIndex = 0;
                    } else if (event.key === Qt.Key_End) {
                        tabBox.currentIndex = n - 1;
                    } else {
                        return;
                    }
                    event.accepted = true;
                }

                Item {
                    id: card
                    width: wnd.bodyW
                    height: wnd.bodyH
                    x: wnd.gLeft
                    y: wnd.gTop
                    // The intro grows the card out of the bar, so the flush edge never moves.
                    transformOrigin: wnd.edge === "top" ? Item.Top
                                   : wnd.edge === "bottom" ? Item.Bottom
                                   : wnd.edge === "left" ? Item.Left
                                   : wnd.edge === "right" ? Item.Right : Item.Center

                    scale: 0.96
                    opacity: 0
                    Component.onCompleted: intro.start()
                    ParallelAnimation {
                        id: intro
                        onFinished: wnd.settled = true
                        NumberAnimation {
                            target: card
                            property: "scale"
                            to: 1
                            duration: 320
                            easing.type: Easing.OutBack
                            easing.overshoot: 1.15
                        }
                        NumberAnimation {
                            target: card
                            property: "opacity"
                            to: 1
                            duration: 200
                            easing.type: Easing.OutSine
                        }
                    }

                    Rectangle {
                        id: chassis
                        anchors.fill: parent
                        radius: theme.chassis(24)
                        // Square where the card meets the slab; the free corners keep the grammar.
                        // undefined resets the corner, so an unattached card keeps plain radius.
                        topLeftRadius: (wnd.edge === "top" || wnd.edge === "left") && wnd.flatStart ? 0 : undefined
                        topRightRadius: (wnd.edge === "top" && wnd.flatEnd) || (wnd.edge === "right" && wnd.flatStart) ? 0 : undefined
                        bottomLeftRadius: (wnd.edge === "bottom" && wnd.flatStart) || (wnd.edge === "left" && wnd.flatEnd) ? 0 : undefined
                        bottomRightRadius: (wnd.edge === "bottom" || wnd.edge === "right") && wnd.flatEnd ? 0 : undefined
                        color: theme.faded(theme.base)
                        // TrayDrawer.qml:133: an attached card has no border, or its top
                        // hairline composites over the wallpaper and reads as a seam.
                        border.width: wnd.edge === "" ? 1 : 0
                        border.color: Qt.rgba(theme.surface2.r, theme.surface2.g, theme.surface2.b, 0.6)
                        clip: true

                        Text {
                            anchors.centerIn: parent
                            visible: strip.count === 0
                            text: "No open windows"
                            font.family: theme.uiFont
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: theme.subtext0
                        }

                        Flickable {
                            id: flick
                            anchors.fill: parent
                            anchors.margins: wnd.pad
                            visible: strip.count > 0
                            clip: true
                            // KWin steps the selection on a wheel event itself.
                            interactive: false
                            contentWidth: wnd.stripW
                            contentHeight: height
                            Behavior on contentX {
                                enabled: wnd.settled
                                NumberAnimation { duration: 280; easing.type: Easing.OutCubic }
                            }

                            Row {
                                x: wnd.stripX
                                spacing: wnd.gap
                                height: wnd.cardH

                                Repeater {
                                    id: strip
                                    model: tabBox.model
                                    onCountChanged: Qt.callLater(() => wnd.ensureVisible(tabBox.currentIndex))

                                    delegate: Item {
                                        id: cardItem

                                        width: wnd.cardW
                                        height: wnd.cardH
                                        z: 1

                                        readonly property bool current: index === tabBox.currentIndex
                                        readonly property bool minimized: model.minimized === true
                                        readonly property bool closable: model.closeable === true
                                                                         && typeof tabBox.model.close !== "undefined"

                                        scale: cardMA.pressed ? 0.97 : (cardMA.containsMouse ? 1.02 : 1)
                                        Behavior on scale {
                                            NumberAnimation { duration: 250; easing.type: Easing.OutQuint }
                                        }

                                        Rectangle {
                                            id: tile
                                            anchors.fill: parent
                                            radius: theme.outer(14)
                                            // The current card lifts one surface step; the accent stays a ring.
                                            color: cardItem.current ? theme.surface2 : theme.surface1
                                            Behavior on color {
                                                ColorAnimation { duration: 150; easing.type: Easing.OutCubic }
                                            }
                                        }

                                        // M3 state layer, the dock's values.
                                        Rectangle {
                                            anchors.fill: parent
                                            radius: tile.radius
                                            color: theme.text
                                            opacity: cardMA.pressed ? 0.12 : (cardMA.containsMouse ? 0.08 : 0)
                                            Behavior on opacity {
                                                NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
                                            }
                                        }

                                        Rectangle {
                                            id: thumbBox
                                            x: 6
                                            y: 6
                                            width: wnd.thumbW
                                            height: wnd.thumbH
                                            radius: theme.inner(6)
                                            color: Qt.rgba(theme.text.r, theme.text.g, theme.text.b, 0.06)
                                            clip: true

                                            // Renders inside KWin's own scene: no portal, no permission.
                                            KWin.WindowThumbnail {
                                                id: thumb
                                                anchors.fill: parent
                                                wId: model.windowId
                                            }

                                            // A minimized window has no texture, so the icon stands in.
                                            Kirigami.Icon {
                                                anchors.centerIn: parent
                                                width: Math.round(Math.min(48, parent.height * 0.42))
                                                height: width
                                                visible: cardItem.minimized || thumb.implicitWidth <= 0
                                                opacity: 0.8
                                                roundToIconSize: false
                                                source: model.icon
                                                fallback: "application-x-executable"
                                            }
                                        }

                                        // Caption row, the dock preview's layout: glyph, title, close.
                                        Item {
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: thumbBox.bottom
                                            anchors.leftMargin: 8
                                            anchors.rightMargin: 6
                                            anchors.topMargin: 4
                                            height: wnd.captionH

                                            Kirigami.Icon {
                                                id: badge
                                                anchors.left: parent.left
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: 14
                                                height: 14
                                                roundToIconSize: false
                                                source: model.icon
                                                fallback: "application-x-executable"
                                            }

                                            Text {
                                                anchors.left: badge.right
                                                anchors.right: closeBtn.left
                                                anchors.leftMargin: 6
                                                anchors.rightMargin: 4
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: model.caption
                                                textFormat: Text.PlainText
                                                elide: Text.ElideRight
                                                font.family: theme.uiFont
                                                font.pixelSize: 12
                                                font.weight: cardItem.current ? Font.Bold : Font.Medium
                                                color: cardItem.minimized ? theme.subtext0 : theme.text
                                                Behavior on color {
                                                    ColorAnimation { duration: 150; easing.type: Easing.OutCubic }
                                                }
                                            }

                                            // Always reserves its width, so a caption never reflows on hover.
                                            Rectangle {
                                                id: closeBtn
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: 20
                                                height: 20
                                                radius: theme.inner(width / 2)
                                                color: closeMA.containsMouse
                                                       ? Qt.rgba(theme.text.r, theme.text.g, theme.text.b, 0.15)
                                                       : "transparent"
                                                // closeMA takes the hover off cardMA.
                                                opacity: cardItem.closable
                                                         && (cardMA.containsMouse || closeMA.containsMouse) ? 1 : 0
                                                Behavior on opacity { NumberAnimation { duration: 120 } }

                                                Text {
                                                    anchors.centerIn: parent
                                                    text: "×"
                                                    font.family: theme.uiFont
                                                    font.pixelSize: 14
                                                    color: theme.text
                                                }

                                                MouseArea {
                                                    id: closeMA
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    enabled: closeBtn.opacity > 0.5
                                                    onClicked: tabBox.model.close(index)
                                                }
                                            }
                                        }

                                        MouseArea {
                                            id: cardMA
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            z: -1
                                            // Qt re-delivers hover under a still cursor when the scene shifts.
                                            onPositionChanged: mouse => {
                                                const p = cardItem.mapToItem(null, mouse.x, mouse.y);
                                                const moved = wnd.lastHover.x >= 0
                                                    && (Math.abs(p.x - wnd.lastHover.x) >= 2
                                                        || Math.abs(p.y - wnd.lastHover.y) >= 2);
                                                wnd.lastHover = p;
                                                if (wnd.settled && moved)
                                                    tabBox.currentIndex = index;
                                            }
                                            // With a modifier still held the release activates.
                                            onClicked: {
                                                if (tabBox.noModifierGrab)
                                                    tabBox.model.activate(index);
                                                else
                                                    tabBox.currentIndex = index;
                                            }
                                        }
                                    }
                                }
                            }

                            // The launcher's highlight: leading edge 250ms, trailing 450ms.
                            Rectangle {
                                id: ring
                                z: 3
                                readonly property int idx: Math.min(tabBox.currentIndex, strip.count - 1)
                                property int prevIdx: 0
                                Component.onCompleted: prevIdx = Math.max(0, idx)
                                onIdxChanged: {
                                    if (idx < 0)
                                        return;
                                    if (idx > prevIdx) {
                                        rightAnim.duration = 250;
                                        leftAnim.duration = 450;
                                    } else if (idx < prevIdx) {
                                        leftAnim.duration = 250;
                                        rightAnim.duration = 450;
                                    }
                                    prevIdx = idx;
                                }

                                readonly property real targetLeft: wnd.stripX + Math.max(0, idx) * (wnd.cardW + wnd.gap)
                                readonly property real targetRight: targetLeft + wnd.cardW
                                property real actualLeft: targetLeft
                                property real actualRight: targetRight
                                Behavior on actualLeft {
                                    enabled: wnd.settled
                                    NumberAnimation { id: leftAnim; easing.type: Easing.OutExpo }
                                }
                                Behavior on actualRight {
                                    enabled: wnd.settled
                                    NumberAnimation { id: rightAnim; easing.type: Easing.OutExpo }
                                }

                                x: actualLeft
                                y: 0
                                width: actualRight - actualLeft
                                height: wnd.cardH
                                radius: theme.outer(14)
                                color: "transparent"
                                border.width: 2
                                border.color: theme.mauve
                                opacity: strip.count > 0 && idx >= 0 ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: 170 } }
                            }
                        }
                    }
                }
            }

            onSceneGraphError: {
                // Left blank deliberately: QtQuick posts qFatal() on a graphics reset otherwise.
            }
        }
    }
}
