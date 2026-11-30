import "../../services/settings"
import QtQuick

BarModuleCard {
    id: card
    moduleId: "bat"

    SettingsRow {
        host: card.host
        label: "Battery shape"
        glyph: "\u{f0079}"
        desc: "classic is the gradient wave fill; minimal adds a cap; text drops the pill"
        SettingsChips {
            host: card.host
            options: ["classic", "minimal", "text"]
            current: "" + ShellSettings.value("bar.batStyle", "classic")
            onPicked: v => ShellSettings.setValue("bar.batStyle", v)
        }
    }

    SettingsRow {
        host: card.host
        label: "Show percentage"
        glyph: "\u{f03f0}"
        desc: "Charge level beside the icon; off leaves the icon alone. Desktops never show it"
        SettingsToggle {
            host: card.host
            checked: ShellSettings.value("bar.batShowPercent", true) !== false
            onToggled: v => ShellSettings.setValue("bar.batShowPercent", v)
        }
    }
}
