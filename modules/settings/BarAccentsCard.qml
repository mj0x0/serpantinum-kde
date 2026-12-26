import "../../services/settings"
import "../../services/theme"
import "../../services/bar/BarModules.js" as BarModules
import QtQuick
import QtQuick.Layouts

BarModuleCard {
    id: card
    moduleId: ""
    title: "Accent colours"
    glyph: "\u{f03d8}"

    readonly property var roles: ["text", "mauve", "sapphire", "green", "yellow", "peach", "pink", "red"]

    // def "" means the stock colour is not a role; unset keeps it.
    readonly property bool mediaIsMini: {
        let v = "" + ShellSettings.value("bar.mediaStyle", "");
        if (v === "") v = ("" + ShellSettings.value("bar.media.style", "classic")) === "mini" ? "mini" : "classic";
        return v === "mini";
    }

    readonly property var entries: [
        { mod: "network", label: "Network",     key: "bar.networkAccent",    def: "" },
        { mod: "bt",      label: "Bluetooth",   key: "bar.btAccent",         def: "" },
        { mod: "vol",     label: "Volume",      key: "bar.volAccent",        def: "" },
        { mod: "awake",   label: "Keep awake",  key: "bar.awakeAccent",      def: "" },
        { mod: "power",   label: "Power",       key: "bar.powerAccent",      def: "" },
        { mod: "tray",    label: "Tray",        key: "bar.trayAccent",       def: "" },
        { mod: "notif",   label: "Bell",        key: "bar.notifAccent",      def: "" },
        { mod: "wellbeing", label: "Wellbeing", key: "bar.wellbeingAccent",  def: "" },
        { mod: "media",   label: "Media",       key: "bar.mediaAccent",      def: "mauve" },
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
        case "notif":   return card.host.text;
        case "wellbeing": return card.host.teal;
        case "media":   return card.host.mauve;
        case "power":
            var c = Colors.base16.base0d;
            return Qt.hsla(Math.max(0, c.hslHue), c.hslSaturation, Math.max(c.hslLightness, 0.55), 1);
        }
        return card.host.overlay0;
    }
    readonly property var swatches: {
        var out = [];
        for (var i = 0; i < card.roles.length; i++)
            out.push({ key: card.roles[i], color: card.host[card.roles[i]] });
        return out;
    }

    Text {
        Layout.fillWidth: true
        text: "Palette roles, so they re-theme with the wallpaper; the arrow in each palette restores the stock colour"
        font.family: card.host.fontFamily
        font.pixelSize: card.host.s(11)
        color: card.host.subtext0
        wrapMode: Text.Wrap
    }

    GridLayout {
        id: grid
        Layout.fillWidth: true
        columns: Math.max(1, Math.min(3, Math.floor(width / card.host.s(215))))
        columnSpacing: card.host.s(6)
        rowSpacing: card.host.s(6)
        uniformCellWidths: true

        Repeater {
            model: card.entries
            delegate: SettingsRow {
                id: accentRow
                required property var modelData
                host: card.host
                // Upstream shows the media picker only for mini (BarMediaCard.qml:22
                // showAccent: isMini) — it is the only body that paints with it.
                visible: modelData.mod !== "media" || card.mediaIsMini
                searchable: visible
                label: modelData.label
                searchTitle: modelData.label + " accent"
                settingId: modelData.mod + "_accent"
                glyph: modelData.icon || (BarModules.INFO[modelData.mod] || ({})).icon || ""
                searchKeywords: "colour color tint"
                SettingsTintPick {
                    host: card.host
                    readonly property string stored: "" + ShellSettings.value(accentRow.modelData.key, "")
                    options: card.swatches
                    current: stored !== "" ? stored : accentRow.modelData.def
                    unsetColor: card.stockColor(accentRow.modelData.mod)
                    resettable: true
                    canReset: stored !== ""
                    onPicked: v => ShellSettings.setValue(accentRow.modelData.key, v)
                    onReset: ShellSettings.setValue(accentRow.modelData.key, "")
                }
            }
        }
    }
}
