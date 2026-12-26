import "../bar/widgets"
import "../../services/layout"
import "../../services/settings"
import "../../services/theme"
import QtQuick

BarModuleCard {
    id: card
    moduleId: "media"

    // Upstream BarModuleRegistry.qml:178-200, less the Christmas variant.
    readonly property var styleVariants: [
        { id: "classic", name: "Classic", desc: "Album thumbnail on a plain background" },
        { id: "ambient", name: "Ambient", desc: "Blurred album art behind the controls" },
        { id: "mini",    name: "Mini",    desc: "Album art and playback time on an accent background" }
    ]
    readonly property var styleOptions: ["classic", "ambient", "mini"]

    styles: card.styleVariants
    currentStyle: card.style
    styleSettingId: "bar_media_style"
    styleKeywords: "media song track style look visual classic ambient album art blur background mini small compact"
    styleIcon: "\u{f075a}"
    styleTitle: "Media style"
    styleDescription: "Choose the visual appearance of the media module"
    stylesFirst: true
    previewVertical: card.isSideBar
    variantPreviewSideHeight: 160
    onStyleSelected: id => ShellSettings.setValue("bar.mediaStyle", id)

    // One real pill per tile: only mediaStyle is forced, so every other knob mirrors
    // the live bar the way upstream's BarPreviewWidget does.
    widgetComponent: Component {
        Item {
            id: previewRoot
            property string variantId: ""

            MatugenColors { id: previewPalette }

            QtObject {
                id: previewBar
                function s(v) { return card.host.s(v); }
                function mmss(secs) {
                    let t = Math.max(0, Math.floor(secs || 0));
                    let m = Math.floor(t / 60), r = t % 60;
                    return (m < 10 ? "0" : "") + m + ":" + (r < 10 ? "0" : "") + r;
                }
                function refreshMusic() {}

                // Mirrors TopBar.qml:92-120 so a tile shows the chrome the user's bar has:
                // a solid/fill/notched bar paints no pill background and no border.
                readonly property bool isSolid: {
                    let st = "" + ShellSettings.value("bar.style", "modular");
                    return st === "solid" || st === "fill" || st === "notched";
                }
                readonly property bool distinctPills: ShellSettings.value("bar.distinctPills", false) === true
                readonly property real pillThick: card.host.s(isSolid && distinctPills ? 42 : 48)
                readonly property real groupedThick: card.host.s(40)
                readonly property real pillRadius: Radius.outer(card.host.s(14))
                readonly property real pillBorderAlpha: isSolid ? 0 : 1
                readonly property color pillBg: isSolid
                    ? (distinctPills ? Qt.darker(previewPalette.surface0, 1.15) : "transparent")
                    : Opacity.faded(previewPalette.base)
                readonly property bool startupCascadeFinished: true
                readonly property bool isMediaActive: true
                readonly property var musicData: ({
                    "status": "Playing", "title": "", "artist": "", "album": "",
                    "length": 222, "position": 84, "timeStr": "", "playerName": "", "artUrl": ""
                })
                readonly property string displayTitle: ""
                readonly property string displayTime: ""
                readonly property string displayArtUrl: ""
                readonly property string shellPath: ""
                readonly property var screen: null
            }

            implicitWidth: Math.max(1, card.isSideBar ? previewBar.pillThick : pill.naturalWidth)
            implicitHeight: Math.max(1, card.isSideBar ? pill.targetHeight : previewBar.pillThick)

            MediaPill {
                id: pill
                barWindow: previewBar
                mocha: previewPalette
                vertical: card.isSideBar
                previewOverrides: ({ mediaStyle: previewRoot.variantId })
            }
        }
    }

    // bar.mediaStyle is the key; the old bar.media.style is read as a fallback so an
    // existing "full" resolves to classic instead of silently resetting.
    readonly property string style: {
        let v = "" + ShellSettings.value("bar.mediaStyle", "");
        if (v === "") {
            let old = "" + ShellSettings.value("bar.media.style", "classic");
            v = old === "full" ? "classic" : old;
        }
        return card.styleOptions.indexOf(v) !== -1 ? v : "classic";
    }

    readonly property bool isMini: card.style === "mini"
    readonly property bool isSideBar: {
        var p = "" + ShellSettings.value("bar.position", "top");
        return p === "left" || p === "right";
    }
    // Guarded the same way MediaPill guards it, or a bad value shows NaN here and 120 there.
    readonly property int configuredWidth: {
        let v = Number(ShellSettings.value("bar.mediaWidth", 120));
        return isFinite(v) ? Math.max(80, Math.min(300, Math.round(v))) : 120;
    }
    readonly property bool showIcon: Boolean(ShellSettings.value("bar.mediaShowIcon", true))
    readonly property bool showTime: Boolean(ShellSettings.value("bar.mediaShowTime", true))

    SettingsRow {
        host: card.host
        settingId: "bar_media_info_mode"
        searchKeywords: "media song track duration time position length author artist"
        glyph: "\u{f0954}"
        label: "Secondary info"
        desc: "Choose whether to show the song duration or its author"
        visible: !card.isSideBar && !card.isMini
        searchable: !card.isSideBar && !card.isMini
        SettingsChips {
            host: card.host
            options: ["duration", "author"]
            current: "" + ShellSettings.value("bar.mediaInfoMode", "duration")
            onPicked: v => ShellSettings.setValue("bar.mediaInfoMode", v)
        }
    }

    SettingsRow {
        host: card.host
        settingId: "bar_media_width"
        searchKeywords: "media song track size width length resize"
        glyph: "\u{f0a68}"
        label: "Width"
        desc: "Width of the song title area"
        visible: !card.isSideBar && !card.isMini
        searchable: !card.isSideBar && !card.isMini
        SettingsSlider {
            host: card.host
            from: 80; to: 300; step: 1
            value: card.configuredWidth
            onCommitted: v => ShellSettings.setValue("bar.mediaWidth", Math.round(v))
        }
    }

    SettingsRow {
        host: card.host
        settingId: "bar_media_show_icon"
        searchKeywords: "media song track icon album art cover thumbnail"
        glyph: "\u{f0388}"
        label: "Show icon"
        desc: "Display the album art or music icon"
        SettingsToggle {
            host: card.host
            checked: card.showIcon
            // Mini is only art and clock: the last of the two cannot be turned off.
            enabled: !card.isMini || !checked || card.showTime
            onToggled: v => {
                if (card.isMini && !v && !card.showTime) return;
                ShellSettings.setValue("bar.mediaShowIcon", v);
            }
        }
    }

    SettingsRow {
        host: card.host
        settingId: "bar_media_show_time"
        searchKeywords: "media song track time elapsed remaining position duration clock"
        glyph: "\u{f0954}"
        label: "Show time"
        desc: "Display the playback time next to the album art"
        visible: card.isMini
        searchable: card.isMini
        SettingsToggle {
            host: card.host
            checked: card.showTime
            enabled: !checked || card.showIcon
            onToggled: v => {
                if (!v && !card.showIcon) return;
                ShellSettings.setValue("bar.mediaShowTime", v);
            }
        }
    }

    SettingsRow {
        host: card.host
        settingId: "bar_media_show_controls"
        searchKeywords: "media song track controls buttons play pause previous next"
        glyph: "\u{f040a}"
        label: "Show controls"
        desc: "Display the previous, play and next buttons"
        visible: !card.isMini
        searchable: !card.isMini
        SettingsToggle {
            host: card.host
            checked: ShellSettings.value("bar.mediaShowControls", true) !== false
            onToggled: v => ShellSettings.setValue("bar.mediaShowControls", v)
        }
    }

    SettingsRow {
        host: card.host
        settingId: "bar_media_time_mode"
        searchKeywords: "media song track time elapsed passed remaining left countdown duration position"
        glyph: "\u{f051f}"
        label: "Time display"
        desc: "Show how much of the song has passed or how much is left"
        visible: card.isMini && card.showTime
        searchable: card.isMini && card.showTime
        SettingsChips {
            host: card.host
            options: ["elapsed", "remaining"]
            current: "" + ShellSettings.value("bar.mediaTimeMode", "elapsed")
            onPicked: v => ShellSettings.setValue("bar.mediaTimeMode", v)
        }
    }

    SettingsRow {
        host: card.host
        settingId: "bar_media_hide_when_idle"
        searchKeywords: "media song track hide idle nothing playing empty stopped auto"
        glyph: "\u{f075b}"
        label: "Hide when nothing is playing"
        desc: "Hide the widget from the bar while no media is active"
        SettingsToggle {
            host: card.host
            checked: Boolean(ShellSettings.value("bar.mediaHideWhenIdle", false))
            onToggled: v => ShellSettings.setValue("bar.mediaHideWhenIdle", v)
        }
    }
}
