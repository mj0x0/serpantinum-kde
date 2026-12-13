import "../../services/layout"
import "../../services/reusables" as V2
import "../../services/settings"
import QtQuick

BarModuleCard {
    id: card
    moduleId: "wellbeing"

    readonly property string style: "" + ShellSettings.value("bar.wellbeingStyle", "pill")
    readonly property bool isRing: card.style === "circle" || card.style === "wave"

    SettingsRow {
        host: card.host
        label: "Style"
        glyph: "\u{f0379}"
        desc: "pill adds an inner chip; text is just the label; circle and wave are the ring gauge"
        SettingsChips {
            host: card.host
            options: ["pill", "text", "circle", "wave"]
            current: card.style
            onPicked: v => ShellSettings.setValue("bar.wellbeingStyle", v)
        }
    }

    SettingsRow {
        host: card.host
        label: "Show time"
        glyph: "\u{f051b}"
        desc: "Display today's screen time next to the icon"
        SettingsToggle {
            host: card.host
            checked: ShellSettings.value("bar.wellbeingShowTime", true) !== false
            onToggled: v => ShellSettings.setValue("bar.wellbeingShowTime", v)
        }
    }

    SettingsRow {
        host: card.host
        label: "Ring thickness"
        glyph: "\u{f0766}"
        desc: "Width of the progress ring line"
        visible: card.isRing
        searchable: card.isRing

        V2.NumberSelector {
            id: thickness
            implicitWidth: card.host.s(140)
            implicitHeight: card.host.s(32)
            from: 1
            to: 5
            stepSize: 0.5
            decimals: 1
            value: Number(ShellSettings.value("bar.wellbeingLineThickness", 2))
            baseColor: card.host.surface0
            accentColor: card.host.accent
            buttonColor: card.host.surface1
            buttonTextColor: card.host.text
            textColor: card.host.text
            subTextColor: card.host.subtext0
            borderColor: Qt.alpha(card.host.surface2, 0.6)
            cornerRadius: Radius.outer(card.host.s(8))
            fontFamily: card.host.fontFamily
            fontPixelSize: card.host.s(11)
            onTriggered: ShellSettings.setValue("bar.wellbeingLineThickness", Math.round(thickness.value * 10) / 10)
        }
    }
}
