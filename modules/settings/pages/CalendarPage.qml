import ".."
import "../../../services/settings"
import QtQuick
import QtQuick.Layouts

SettingsPage {
    id: page

    SettingsRow {
        host: page.host
        label: "Style"
        glyph: "\u{f0ed8}"
        desc: "both mark holidays and astronomical events on the grid; orbital is this shell's layout and adds the day schedule and the holiday-region picker, dashboard is upstream's sun arc over a big clock"
        SettingsChips {
            host: page.host
            options: ["orbital", "dashboard"]
            current: "" + ShellSettings.value("calendar.style", "dashboard")
            onPicked: v => ShellSettings.setValue("calendar.style", v)
        }
    }
    SettingsRow {
        host: page.host
        label: "Week starts"
        glyph: "\u{f00ed}"
        desc: "Locale follows your system"
        SettingsChips {
            host: page.host
            options: ["locale", "sunday", "monday"]
            current: "" + ShellSettings.value("calendar.weekStart", "locale")
            onPicked: v => ShellSettings.setValue("calendar.weekStart", v)
        }
    }
    SettingsRow {
        host: page.host
        label: "Astronomical events"
        glyph: "\u{f0594}"
        desc: "Solstices, equinoxes and the four moon phases, beside the holidays"
        SettingsToggle {
            host: page.host
            checked: ShellSettings.value("calendar.astro", false) === true
            onToggled: v => ShellSettings.setValue("calendar.astro", v)
        }
    }
}
