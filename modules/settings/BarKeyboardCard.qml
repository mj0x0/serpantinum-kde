import "../../services/settings"
import QtQuick

BarModuleCard {
    id: card
    moduleId: "kb"

    SettingsRow {
        host: card.host
        label: "Show layout"
        glyph: "\u{f0284}"
        desc: "Active keyboard layout beside the icon; off leaves the icon alone"
        SettingsToggle {
            host: card.host
            checked: ShellSettings.value("bar.kbShowLayout", true) !== false
            onToggled: v => ShellSettings.setValue("bar.kbShowLayout", v)
        }
    }
}
