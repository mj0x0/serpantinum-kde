import "../../services/settings"
import QtQuick
import QtQuick.Layouts

BarModuleCard {
    id: card
    moduleId: "timedate"

    readonly property string timeFormat: "" + ShellSettings.value("bar.time.format", "HH:mm:ss")
    readonly property var formatPresets: ["HH:mm", "HH:mm:ss", "hh:mm AP", "hh:mm:ss AP"]
    // A hand-written pattern joins the chips as its own, so the row never highlights
    // a preset the clock is not actually using.
    readonly property var formatOptions: (formatPresets.indexOf(card.timeFormat) !== -1 || card.timeFormat === "")
                                         ? card.formatPresets
                                         : card.formatPresets.concat([card.timeFormat])

    property int previewTick: 0
    Timer { running: true; repeat: true; interval: 1000; onTriggered: card.previewTick++ }
    readonly property string preview: { card.previewTick; return Qt.formatDateTime(new Date(), card.timeFormat); }

    SettingsRow {
        host: card.host
        label: "Clock face"
        glyph: "\u{f00f0}"
        desc: "classic stacks time over date; material drops the minute on a diagonal; badge is a dot matrix"
        SettingsChips {
            host: card.host
            options: ["classic", "material", "badge"]
            current: "" + ShellSettings.value("bar.timeStyle", "classic")
            onPicked: v => ShellSettings.setValue("bar.timeStyle", v)
        }
    }

    SettingsRow {
        host: card.host
        label: "Time format"
        glyph: "\u{f0e97}"
        desc: "Qt date pattern. The clock, notification cards and note timestamps all follow it"
        ColumnLayout {
            spacing: card.host.s(8)
            SettingsChips {
                host: card.host
                options: card.formatOptions
                current: card.timeFormat
                onPicked: v => ShellSettings.setValue("bar.time.format", v)
            }
            RowLayout {
                spacing: card.host.s(10)
                SettingsPathField {
                    host: card.host
                    value: card.timeFormat
                    placeholder: "HH:mm:ss"
                    onCommitted: v => ShellSettings.setValue("bar.time.format", v.trim() === "" ? "HH:mm:ss" : v.trim())
                }
                Text {
                    Layout.fillWidth: true
                    text: card.preview
                    font.family: card.host.fontFamily
                    font.pixelSize: card.host.s(13)
                    font.bold: true
                    color: card.host.text
                    elide: Text.ElideRight
                }
            }
        }
    }

    SettingsRow {
        host: card.host
        label: "Show date"
        glyph: "\u{f00ed}"
        desc: "Display the date text alongside the clock"
        SettingsToggle {
            host: card.host
            checked: ShellSettings.value("bar.timeShowDate", true) !== false
            onToggled: v => ShellSettings.setValue("bar.timeShowDate", v)
        }
    }
}
