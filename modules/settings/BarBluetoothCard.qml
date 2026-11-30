import "../../services/settings"
import QtQuick

BarModuleCard {
    id: card
    moduleId: "bt"

    SettingsRow {
        host: card.host
        label: "Show device name"
        glyph: "\u{f0284}"
        desc: "Connected device beside the icon; off leaves the icon alone"
        SettingsToggle {
            host: card.host
            checked: ShellSettings.value("bar.btShowName", true) !== false
            onToggled: v => ShellSettings.setValue("bar.btShowName", v)
        }
    }
}
