import "../../services/settings"
import QtQuick

BarModuleCard {
    id: card
    moduleId: "vol"

    SettingsRow {
        host: card.host
        label: "Show percentage"
        glyph: "\u{f03f0}"
        desc: "Output volume beside the icon; off leaves the icon alone"
        SettingsToggle {
            host: card.host
            checked: ShellSettings.value("bar.volShowPercent", true) !== false
            onToggled: v => ShellSettings.setValue("bar.volShowPercent", v)
        }
    }
}
