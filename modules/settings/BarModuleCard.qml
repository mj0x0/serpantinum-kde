// One bar module's options, upstream's bar/modules/BarModuleCard.qml. A card that fills
// `styles` also gets upstream's variant tiles: one live preview of the module per style.

import "../../services/audio"
import "../../services/layout"
import QtQuick
import QtQuick.Layouts
import "../../services/bar/BarModules.js" as BarModules

Rectangle {
    id: card
    required property var host
    required property string moduleId
    default property alias content: contentCol.data

    readonly property var info: BarModules.INFO[card.moduleId] || ({})
    property string title: card.info.label || ""
    property string glyph: card.info.icon || ""

    // Upstream BarModuleCard.qml:19-32. Every one is optional: a card that sets no
    // `styles` renders exactly as it did before the tiles existed.
    property var styles: []
    property string currentStyle: ""
    property string styleSettingId: ""
    property string styleKeywords: ""
    property string styleIcon: "\u{f0493}"
    property string styleTitle: ""
    property string styleDescription: ""
    property bool stylesFirst: false
    property Component widgetComponent: null
    // Upstream's preview box is s(72) on a top bar and s(sideHeight) on a side one.
    property real variantPreviewHeight: 72
    property real variantPreviewSideHeight: 140
    property bool previewVertical: false

    signal styleSelected(string id)

    Layout.fillWidth: true
    implicitHeight: cardCol.implicitHeight + card.host.s(24)
    radius: Radius.outer(card.host.s(8))
    color: Qt.alpha(card.host.surface0, 0.4)
    border.width: 1
    border.color: Qt.alpha(card.host.surface2, 0.6)

    ColumnLayout {
        id: cardCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: card.host.s(12)
        spacing: card.host.s(6)

        RowLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: card.host.s(2)
            spacing: card.host.s(8)

            Text {
                visible: card.glyph !== ""
                text: card.glyph
                font.family: card.host.glyphFamily
                font.pixelSize: card.host.s(14)
                color: card.host.subtext0
            }
            Text {
                Layout.fillWidth: true
                text: card.title
                font.family: card.host.fontFamily
                font.pixelSize: card.host.s(14)
                font.bold: true
                color: card.host.text
                elide: Text.ElideRight
            }
        }

        Loader {
            Layout.fillWidth: true
            active: card.stylesFirst && card.styles.length > 0
            visible: active
            sourceComponent: styleRow
        }

        ColumnLayout {
            id: contentCol
            Layout.fillWidth: true
            spacing: card.host.s(6)
        }

        Loader {
            Layout.fillWidth: true
            active: !card.stylesFirst && card.styles.length > 0
            visible: active
            sourceComponent: styleRow
        }
    }

    // Upstream BarModuleCard.qml:150-191. Our SettingsRow has no bottomContent slot, so
    // the tiles sit under the row rather than inside it.
    Component {
        id: styleRow

        ColumnLayout {
            spacing: card.host.s(6)

            SettingsRow {
                host: card.host
                settingId: card.styleSettingId
                searchKeywords: card.styleKeywords
                glyph: card.styleIcon
                label: card.styleTitle
                desc: card.styleDescription
            }

            GridLayout {
                id: stylesGrid
                Layout.fillWidth: true
                columns: Math.max(1, Math.min(3, Math.floor(cardCol.width / card.host.s(160))))
                rowSpacing: card.host.s(10)
                columnSpacing: card.host.s(10)

                Repeater {
                    model: card.styles

                    delegate: Rectangle {
                        id: tile
                        required property var modelData

                        readonly property bool selected: card.currentStyle === tile.modelData.id
                        property real popScale: 1.0
                        property real flashOpacity: 0.0

                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        implicitHeight: innerCol.implicitHeight + card.host.s(16)
                        radius: Radius.outer(card.host.s(8))
                        clip: true

                        color: mouse.pressed
                            ? Qt.darker(card.host.surface0, 1.15)
                            : (tile.selected
                                ? (mouse.containsMouse ? Qt.lighter(card.host.surface0, 1.30) : Qt.lighter(card.host.surface0, 1.24))
                                : (mouse.containsMouse ? Qt.lighter(card.host.surface0, 1.10) : card.host.surface0))
                        Behavior on color { ColorAnimation { duration: 150 } }

                        scale: (mouse.pressed ? 0.985 : (mouse.containsMouse ? 1.015 : 1.0)) * tile.popScale
                        Behavior on scale { NumberAnimation { duration: 250; easing.type: Easing.OutQuint } }

                        Rectangle {
                            anchors.fill: parent
                            radius: parent.radius
                            color: "#ffffff"
                            opacity: tile.flashOpacity
                            visible: tile.flashOpacity > 0.001
                        }

                        NumberAnimation {
                            id: flashAnim
                            target: tile
                            property: "flashOpacity"
                            to: 0
                            duration: 400
                            easing.type: Easing.OutExpo
                        }

                        SequentialAnimation {
                            id: popAnim
                            NumberAnimation { target: tile; property: "popScale"; to: 1.02; duration: 100; easing.type: Easing.OutQuad }
                            NumberAnimation { target: tile; property: "popScale"; to: 1.0; duration: 400; easing.type: Easing.OutQuint }
                        }

                        MouseArea {
                            id: mouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                popAnim.start();
                                tile.flashOpacity = 0.15;
                                flashAnim.start();
                                Sounds.playSfx("reusables/clickbutton/click.wav");
                                card.styleSelected(tile.modelData.id);
                            }
                        }

                        ColumnLayout {
                            id: innerCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: card.host.s(8)
                            spacing: card.host.s(8)

                            // Upstream BarModulePreview.qml: a clipped box with the face
                            // scaled to fit, built only while the tile is on screen.
                            Rectangle {
                                id: box
                                Layout.fillWidth: true
                                implicitHeight: card.host.s(card.previewVertical ? card.variantPreviewSideHeight : card.variantPreviewHeight)
                                radius: Radius.outer(card.host.s(8))
                                color: Qt.darker(card.host.mantle, 1.1)
                                clip: true

                                readonly property bool onScreen: tile.visible

                                Item {
                                    anchors.fill: parent
                                    enabled: false

                                    Loader {
                                        id: faceLoader
                                        anchors.centerIn: parent
                                        width: item ? item.implicitWidth : 0
                                        height: item ? item.implicitHeight : 0
                                        scale: Math.min(1.0, Math.min((box.width - card.host.s(16)) / Math.max(1, width),
                                                                      (box.height - card.host.s(16)) / Math.max(1, height)))
                                        asynchronous: false
                                        active: card.widgetComponent !== null && box.onScreen
                                        sourceComponent: card.widgetComponent

                                        onLoaded: {
                                            if (item) {
                                                item.width = Qt.binding(function () { return item.implicitWidth; });
                                                item.height = Qt.binding(function () { return item.implicitHeight; });
                                                item.variantId = tile.modelData.id;
                                            }
                                        }
                                    }
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.leftMargin: card.host.s(2)
                                Layout.rightMargin: card.host.s(2)
                                text: tile.modelData.name || ""
                                font.family: card.host.fontFamily
                                font.pixelSize: card.host.s(13)
                                font.weight: Font.Bold
                                color: card.host.text
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.leftMargin: card.host.s(2)
                                Layout.rightMargin: card.host.s(2)
                                Layout.bottomMargin: card.host.s(2)
                                visible: text !== ""
                                text: tile.modelData.desc || ""
                                font.family: card.host.fontFamily
                                font.pixelSize: card.host.s(11)
                                color: card.host.subtext0
                                wrapMode: Text.Wrap
                            }
                        }
                    }
                }

                // Balances a short last row. Upstream only tests the column count; it
                // always has four variants, where we would get an empty extra row.
                Item {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    visible: stylesGrid.columns === 3 && (card.styles.length % 3) !== 0
                }
            }
        }
    }
}
