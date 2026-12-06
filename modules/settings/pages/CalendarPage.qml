import ".."
import "../../../services/layout"
import "../../../services/reusables" as V2
import "../../../services/settings"
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

SettingsPage {
    id: page

    // Both calendar styles read the region from this flat file, not from settings.json.
    readonly property string khdumpPath: ("" + Quickshell.shellDir).replace(/^file:\/\//, "") + "/helpers/kholidays/khdump"
    readonly property string regionFile: Quickshell.env("HOME") + "/.config/quickshell/calendar-region"
    property string region: "il_en-us"
    property var regions: []
    property bool regionsProbed: false
    property string regionQuery: ""

    readonly property var regionMatches: {
        let q = page.regionQuery.trim().toLowerCase();
        if (q === "")
            return page.regions;
        return page.regions.filter(r => r.name.toLowerCase().indexOf(q) !== -1 || r.code.toLowerCase().indexOf(q) !== -1);
    }
    // 26 names are shared by more than one region, so the code goes beside the name.
    readonly property string regionLabel: {
        for (let i = 0; i < page.regions.length; i++) {
            if (page.regions[i].code === page.region)
                return page.regions[i].name + " (" + page.region + ")";
        }
        return page.region;
    }

    function setRegion(code) {
        page.region = code;
        Quickshell.execDetached(["sh", "-c",
            "mkdir -p \"$(dirname \"$1\")\" && printf '%s' \"$2\" > \"$1\"",
            "_", page.regionFile, code]);
    }

    Process {
        running: true
        command: ["sh", "-c", "cat \"$1\" 2>/dev/null || echo ''", "_", page.regionFile]
        stdout: StdioCollector {
            onStreamFinished: {
                let v = (this.text || "").trim();
                if (v !== "")
                    page.region = v;
            }
        }
    }

    Process {
        running: true
        command: ["sh", "-c", "[ -x \"$1\" ] && \"$1\" --regions || echo '[]'", "_", page.khdumpPath]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    page.regions = JSON.parse((this.text || "").trim() || "[]");
                } catch (e) {
                    page.regions = [];
                }
                page.regionsProbed = true;
            }
        }
    }

    SettingsRow {
        host: page.host
        label: "Style"
        glyph: "\u{f0ed8}"
        desc: "both mark holidays and astronomical events on the grid; orbital is this shell's layout and adds the day schedule, dashboard is upstream's sun arc over a big clock"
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
    SettingsRow {
        host: page.host
        label: "Holiday region"
        glyph: "\u{f01e7}"
        searchKeywords: "holidays country kholidays locale"
        desc: !page.regionsProbed ? "Looking for the holiday helper"
            : page.regions.length === 0
            ? "helpers/kholidays/khdump is missing; install.sh builds it"
            : "Whose holidays both styles mark on the grid. Now: " + page.regionLabel
        ColumnLayout {
            spacing: page.host.s(6)
            // Gate the container, never the children: a top-level layout takes its implicit
            // size once at completion, so a child hidden at construction zeroes it for good.
            // Both slots below are the same height, which keeps that size constant.
            visible: page.regions.length > 0

            V2.Input {
                Layout.preferredWidth: page.host.s(280)
                Layout.preferredHeight: page.host.s(32)
                placeholderText: "Search " + page.regions.length + " regions"
                baseColor: page.host.surface0
                accentColor: page.host.accent
                textColor: page.host.text
                subTextColor: page.host.subtext0
                borderColor: Qt.alpha(page.host.surface2, 0.6)
                cornerRadius: Radius.outer(page.host.s(8))
                fontFamily: page.host.fontFamily
                fontPixelSize: page.host.s(11)
                onTextEdited: t => page.regionQuery = t
            }

            ListView {
                Layout.preferredWidth: page.host.s(280)
                Layout.preferredHeight: page.host.s(180)
                visible: page.regionMatches.length > 0
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: page.regionMatches
                delegate: Rectangle {
                    id: regRow
                    required property var modelData
                    readonly property bool isCurrent: !!regRow.modelData && regRow.modelData.code === page.region
                    width: ListView.view.width
                    height: page.host.s(26)
                    radius: Radius.outer(page.host.s(6))
                    color: regRow.isCurrent ? Qt.alpha(page.host.accent, 0.18) : (rowMa.containsMouse ? page.host.surface2 : "transparent")
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: page.host.s(10)
                        anchors.rightMargin: page.host.s(10)
                        spacing: page.host.s(6)
                        Text {
                            Layout.fillWidth: true
                            text: regRow.modelData.name
                            elide: Text.ElideRight
                            font.family: page.host.fontFamily
                            font.pixelSize: page.host.s(11)
                            color: regRow.isCurrent ? page.host.accent : page.host.text
                        }
                        Text {
                            text: regRow.modelData.code
                            font.family: page.host.fontFamily
                            font.pixelSize: page.host.s(10)
                            color: page.host.subtext0
                        }
                    }
                    MouseArea {
                        id: rowMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: page.setRegion(regRow.modelData.code)
                    }
                }
            }

            Text {
                Layout.preferredWidth: page.host.s(280)
                Layout.preferredHeight: page.host.s(180)
                visible: page.regionMatches.length === 0
                clip: true
                text: "No region matches \u201c" + page.regionQuery + "\u201d"
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                font.family: page.host.fontFamily
                font.pixelSize: page.host.s(11)
                color: page.host.subtext0
            }

            Text {
                Layout.preferredWidth: page.host.s(280)
                visible: page.regions.length > 0 && page.regionMatches.length === 0
                text: "No region matches \"" + page.regionQuery + "\""
                wrapMode: Text.WordWrap
                font.family: page.host.fontFamily
                font.pixelSize: page.host.s(11)
                color: page.host.subtext0
            }
        }
    }
}
