// Excluded apps for FocusTime, ported from guide/wellbeing/WellbeingSettingsView.qml:194-225.
// Daily limits and the limit overlay are deliberately not ported.

import ".."
import "../../../services/caching"
import "../../../services/layout"
import "../../../services/reusables" as V2
import "../../../services/settings"
import "../../../services/shims"
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

SettingsPage {
    id: page

    Caching { id: paths }

    readonly property var rootObj: page.host
    readonly property string scriptsDir: ("" + Quickshell.shellDir).replace(/^file:\/\//, "") + "/modules/focustime"

    readonly property var excludedApps: {
        var v = ShellSettings.value("focustime.excludedApps", null);
        return (v && typeof v.length === "number") ? v : [];
    }

    property var knownApps: []
    property string appPickerMode: ""

    function setAppExcluded(appClass, excluded) {
        let list = page.excludedApps.filter(function (c) {
            return c !== appClass;
        });
        if (excluded)
            list.push(appClass);
        ShellSettings.setValue("focustime.excludedApps", list);
    }

    function openAppPicker(mode) {
        appsProc.running = true;
        page.appPickerMode = mode;
    }

    function closeAppPicker() {
        page.appPickerMode = "";
    }

    function isAppTaken(appClass, mode) {
        let key = String(appClass).toLowerCase();
        return page.excludedApps.some(function (c) {
            return String(c).toLowerCase() === key;
        });
    }

    function applyPickedApp(appClass) {
        page.setAppExcluded(appClass, true);
        page.closeAppPicker();
    }

    function iconSource(ic) {
        return AppMatcher.iconSource(ic);
    }

    // No DesktopEntries fallback: get_stats.py already names and finds icons for the
    // `game:` rows and Ren'Py windows no .desktop file describes.
    function appInfo(appClass) {
        for (let i = 0; i < page.knownApps.length; i++)
            if (page.knownApps[i].class === appClass)
                return page.knownApps[i];
        return {
            "class": appClass,
            "name": appClass,
            "icon": ""
        };
    }

    Process {
        id: appsProc
        command: ["python3", page.scriptsDir + "/get_stats.py", "--list-apps", "--db-dir", paths.getStateDir("focustime")]
        stdout: StdioCollector {
            onStreamFinished: {
                // A failed run must not wipe a list we already have.
                try {
                    let v = JSON.parse(this.text);
                    if (Array.isArray(v))
                        page.knownApps = v;
                } catch (e) {}
            }
        }
    }

    Component.onCompleted: appsProc.running = true

    component AppLabel: RowLayout {
        id: appLabel
        property string appClass: ""
        readonly property var info: page.appInfo(appLabel.appClass)
        spacing: page.host.s(10)

        Rectangle {
            Layout.preferredWidth: page.host.s(32)
            Layout.preferredHeight: page.host.s(32)
            radius: Math.round(page.host.s(32) * 0.28)
            color: page.host.surface0

            Image {
                id: appIcon
                anchors.fill: parent
                anchors.margins: page.host.s(4)
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                mipmap: true
                sourceSize: {
                    let sz = Math.max(1, Math.ceil(page.host.s(32) * (Screen.devicePixelRatio || 1)));
                    return Qt.size(sz, sz);
                }
                visible: status === Image.Ready && !AppMatcher.iconMissing(source)
                source: page.iconSource(appLabel.info.icon)
            }

            Text {
                anchors.centerIn: parent
                visible: !appIcon.visible && appIcon.status !== Image.Loading
                text: appLabel.info.name ? appLabel.info.name.charAt(0).toUpperCase() : "?"
                font.family: page.host.fontFamily
                font.pixelSize: page.host.s(13)
                font.bold: true
                color: page.host.text
            }
        }

        Text {
            Layout.fillWidth: true
            elide: Text.ElideRight
            font.family: page.host.fontFamily
            font.pixelSize: page.host.s(13)
            color: page.host.text
            text: appLabel.info.name
        }
    }

    SettingsRow {
        host: page.host
        settingId: "focustime_excluded_apps"
        searchKeywords: "focus time wellbeing screen time excluded ignore apps tracking"
        glyph: "\u{f0209}"
        label: I18n.t("guide.wellbeing.settings.excluded_apps")
        desc: I18n.t("guide.wellbeing.settings.excluded_apps_desc")

        V2.IconButton {
            size: page.host.s(32)
            Layout.preferredWidth: page.host.s(32)
            Layout.preferredHeight: page.host.s(32)
            cornerRadius: Radius.outer(page.host.s(8))
            buttonIcon: "\u{f0415}"
            centerInk: true
            iconFontSize: page.host.s(15)
            accentColor: page.host.accent
            textColor: page.host.crust
            onClicked: page.openAppPicker("exclude")
        }
    }

    Text {
        Layout.fillWidth: true
        Layout.topMargin: page.host.s(6)
        Layout.bottomMargin: page.host.s(6)
        horizontalAlignment: Text.AlignHCenter
        visible: page.excludedApps.length === 0
        text: I18n.t("guide.wellbeing.settings.no_excluded")
        font.family: page.host.fontFamily
        font.pixelSize: page.host.s(11)
        color: page.host.overlay0
    }

    Repeater {
        model: page.excludedApps

        delegate: SettingsRow {
            id: excludedRow
            host: page.host
            searchable: false
            required property string modelData
            customLeftContent: Component {
                AppLabel {
                    appClass: excludedRow.modelData
                }
            }

            V2.DeleteButton {
                size: page.host.s(32)
                Layout.preferredWidth: page.host.s(32)
                Layout.preferredHeight: page.host.s(32)
                cornerRadius: Radius.outer(page.host.s(8))
                centerInk: true
                iconFontSize: page.host.s(15)
                accentColor: page.host.surface1
                onClicked: page.setAppExcluded(excludedRow.modelData, false)
            }
        }
    }

    FocusTimeAppPicker {
        tab: page
    }
}
