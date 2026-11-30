import "../../services/settings"
import QtQuick

BarModuleCard {
    id: card
    moduleId: "network"

    SettingsRow {
        host: card.host
        label: "Show label"
        glyph: "\u{f0284}"
        desc: "Wi-Fi name or Ethernet status beside the icon; off leaves the icon alone"
        SettingsToggle {
            host: card.host
            checked: ShellSettings.value("bar.networkShowLabel", true) !== false
            onToggled: v => ShellSettings.setValue("bar.networkShowLabel", v)
        }
    }
}
