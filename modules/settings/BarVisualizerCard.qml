import "../../services/bar"
import "../../services/settings"
import QtQuick

BarModuleCard {
    id: card
    moduleId: "vis"

    readonly property bool vertical: BarState.isVertical
    readonly property var alignOptions: card.vertical ? ["left", "center", "right"] : ["top", "center", "bottom"]

    SettingsRow {
        host: card.host
        label: "Amount of bars"
        glyph: "\u{f0128}"
        desc: "Number of frequency bars to display"
        SettingsSlider {
            host: card.host
            from: 4; to: 64; step: 1
            value: Number(ShellSettings.value("bar.visBarCount", card.vertical ? 12 : 16))
            onCommitted: v => ShellSettings.setValue("bar.visBarCount", v)
        }
    }

    SettingsRow {
        host: card.host
        label: "Alignment"
        glyph: card.vertical ? "\u{f11c3}" : "\u{f11c6}"
        desc: "Center the visualiser or align it to either end"
        SettingsChips {
            host: card.host
            options: card.alignOptions
            // A value left from the other orientation still maps to the same end.
            current: {
                var v = "" + ShellSettings.value("bar.visAlignment", "center");
                return card.alignOptions[(v === "top" || v === "left") ? 0 : ((v === "bottom" || v === "right") ? 2 : 1)];
            }
            onPicked: v => ShellSettings.setValue("bar.visAlignment", v)
        }
    }

    SettingsRow {
        host: card.host
        label: "Continuous wave"
        glyph: "\u{f095b}"
        desc: "Render a smooth fluid wave instead of discrete bars"
        SettingsToggle {
            host: card.host
            checked: ShellSettings.value("bar.visContinuous", false) === true
            onToggled: v => ShellSettings.setValue("bar.visContinuous", v)
        }
    }
}
