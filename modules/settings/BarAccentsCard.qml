import "../../services/settings"
import "../../services/theme"
import "../../services/bar/BarModules.js" as BarModules
import QtQuick

BarModuleCard {
    id: card
    moduleId: ""
    title: "Accent colours"
    glyph: "\u{f03d8}"

    readonly property var roles: ["text", "mauve", "sapphire", "green", "yellow", "peach", "pink", "red"]

    // def "" means unset: the widget keeps its stock colour, offered as the first swatch.
    readonly property var entries: [
        { mod: "network", label: "Network",     key: "bar.networkAccent",    def: "" },
        { mod: "bt",      label: "Bluetooth",   key: "bar.btAccent",         def: "" },
        { mod: "vol",     label: "Volume",      key: "bar.volAccent",        def: "" },
        { mod: "awake",   label: "Keep awake",  key: "bar.awakeAccent",      def: "" },
        { mod: "tray",    label: "Tray",        key: "bar.trayAccent",       def: "" },
        { mod: "power",   label: "Power",       key: "bar.powerAccent",      def: "" },
        { mod: "cpu",     label: "CPU",         key: "bar.sysmonCpuAccent",  def: "mauve",    icon: "\u{f035c}" },
        { mod: "ram",     label: "Memory",      key: "bar.sysmonRamAccent",  def: "sapphire", icon: "\u{f035b}" },
        { mod: "temp",    label: "Temperature", key: "bar.sysmonTempAccent", def: "red",      icon: "\u{f050f}" }
    ]

    // Mirrors each widget's stockAccent.
    function stockColor(mod) {
        switch (mod) {
        case "network": return Colors.md3.primary;
        case "bt":      return Colors.md3.secondary;
        case "vol":     return Colors.md3.tertiary;
        case "awake":   return Colors.palette.secondary60;
        case "tray":    return Colors.palette.neutral_variant80;
        case "power":
            var c = Colors.base16.base0d;
            return Qt.hsla(Math.max(0, c.hslHue), c.hslSaturation, Math.max(c.hslLightness, 0.55), 1);
        }
        return card.host.overlay0;
    }
    function swatches(entry) {
        var out = entry.def === "" ? [{ key: "", color: card.stockColor(entry.mod) }] : [];
        for (var i = 0; i < card.roles.length; i++)
            out.push({ key: card.roles[i], color: card.host[card.roles[i]] });
        return out;
    }

    Repeater {
        model: card.entries
        delegate: SettingsRow {
            id: accentRow
            required property var modelData
            host: card.host
            label: modelData.label + " accent"
            glyph: modelData.icon || (BarModules.INFO[modelData.mod] || ({})).icon || ""
            desc: modelData.def === "" ? "First swatch is the stock colour; the rest are palette roles"
                                       : "Palette role, so it re-themes with the wallpaper"
            searchKeywords: "colour color tint"
            SettingsTintPick {
                host: card.host
                options: card.swatches(accentRow.modelData)
                current: "" + ShellSettings.value(accentRow.modelData.key, accentRow.modelData.def)
                onPicked: v => ShellSettings.setValue(accentRow.modelData.key, v)
            }
        }
    }
}
