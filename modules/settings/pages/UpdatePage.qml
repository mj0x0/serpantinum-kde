// Upstream's AboutTab update panel (guide/AboutTab.qml:144-355) re-hosted as a settings
// page: same state grammar and colours, plus a commit list, which upstream has no view for.

import ".."
import "../../../services/layout"
import "../../../services/settings"
import "../../../services/update"
import QtQuick
import QtQuick.Layouts
import Quickshell

SettingsPage {
    id: page

    readonly property string st: "" + Updater.state

    readonly property var commits: {
        var v = Updater.commits;
        return (v && typeof v.length === "number") ? v : [];
    }
    readonly property var logoutItems: {
        var v = Updater.needsLogout;
        return (v && typeof v.length === "number") ? v : [];
    }
    readonly property var missing: {
        var v = Updater.missingPackages;
        return (v && typeof v.length === "number") ? v : [];
    }

    readonly property color tint: page.st === "error" ? page.host.red
        : (page.st === "needs_system" || page.st === "uncomparable") ? page.host.peach
        : page.st === "ready" ? page.host.green
        : page.host.accent

    readonly property string stateGlyph: page.st === "error" ? "\u{f0028}"
        : page.st === "needs_system" ? "\u{f030b}"
        : page.st === "ready" ? "\u{f0709}"
        : page.st === "detached" ? "\u{f02a2}"
        : page.st === "uncomparable" ? "\u{f05d6}"
        : "\u{f06b0}"

    readonly property string behindText: Updater.behind === 1
        ? "1 commit behind" : Updater.behind + " commits behind"

    readonly property string stateTitle: {
        switch (page.st) {
        case "detached":     return "Updates are off here";
        case "checking":     return "Checking for updates…";
        case "available":    return page.behindText;
        case "applying":     return "Installing the update…";
        case "ready":        return "Update installed";
        case "needs_system": return "Packages are missing";
        case "error":        return "Update failed";
        case "uncomparable": return "Could not compare";
        case "uptodate":     return "Up to date";
        default:             return "Not checked yet";
        }
    }

    readonly property string stateBody: {
        switch (page.st) {
        case "detached":
            // The helper names the reason — not installed, a symlinked checkout, a foreign
            // clone — and they read nothing alike.
            return Updater.errorMessage !== "" ? Updater.errorMessage
                : "This shell is running from a git checkout rather than from an installed "
                + "copy, so it updates with git in that checkout, not from here";
        case "checking":
            return "Fetching from origin";
        case "available":
            return "Installed " + Updater.installedShort + ", origin is at " + Updater.remoteShort
                + (Updater.fileCount > 0
                   ? (Updater.fileCount === 1 ? ". 1 file changes" : ". " + Updater.fileCount + " files change")
                   : "")
                + ". The changes are listed below";
        case "applying":
            return Updater.message !== "" ? Updater.message : "Writing files";
        case "ready":
            return "Now on " + Updater.installedShort + ". Not everything is live yet — see below";
        case "needs_system":
            return (page.missing.length > 0
                    ? "This update needs " + page.missing.join(", ") + ". "
                    : "This update needs packages installed. ")
                + "Run the command below in a terminal; this page never asks for a password";
        case "error":
            return (Updater.errorMessage !== "" ? Updater.errorMessage
                    : (Updater.errorCode !== "" ? Updater.errorCode : "Could not complete the update"))
                + (Updater.errorMessage !== "" && Updater.errorCode !== ""
                   ? " (" + Updater.errorCode + ")" : "");
        case "uncomparable":
            return Updater.compareError !== "" ? Updater.compareError
                : "The clone could not say how far behind origin this install is, so nothing "
                + "is offered to install";
        case "uptodate":
            return Updater.fetchError !== ""
                ? "Installed " + Updater.installedShort + ". Origin could not be reached, so "
                  + "this is the last answer the clone had, not a fresh one"
                : "Installed " + Updater.installedShort + ", the same commit origin is on";
        default:
            return "Installed " + Updater.installedShort + ". Nothing has been checked against origin yet";
        }
    }

    function shortDate(d) {
        var t = "" + (d || "");
        return /^\d{4}-\d{2}-\d{2}/.test(t) ? t.slice(0, 10) : t;
    }

    // Pages are built on every Settings open, so this is where the automatic check gets its
    // chance; nothing networked happens until the Updater decides the last fetch is stale.
    Component.onCompleted: Updater.refresh()

    readonly property int tabIdx: {
        var m = page.host.tabsModel;
        for (let i = 0; i < m.length; i++)
            if (m[i].key === "update")
                return i;
        return -1;
    }
    readonly property bool onThisTab: page.tabIdx >= 0 && page.host.currentTab === page.tabIdx
    onOnThisTabChanged: if (page.onThisTab) Updater.refresh()

    // Nothing here runs the privileged command; it only lands in the clipboard.
    Timer {
        id: reprobe
        interval: 3000
        repeat: true
        property int left: 0
        onTriggered: {
            Updater.refresh();
            if (--reprobe.left <= 0)
                reprobe.stop();
        }
    }
    function copyRootCommand() {
        Quickshell.execDetached(["wl-copy", "--", "" + Updater.rootCommand]);
        reprobe.left = 10;
        reprobe.restart();
    }

    SettingsRow {
        host: page.host
        settingId: "update_status"
        searchKeywords: "update upgrade version commit git origin check install available behind"
        glyph: page.stateGlyph
        label: page.stateTitle
        desc: page.stateBody

        RowLayout {
            spacing: page.host.s(8)

            SettingsBtn {
                host: page.host
                visible: page.st !== "detached" && page.st !== "applying" && page.st !== "ready"
                label: Updater.checking ? "Checking…" : (page.st === "error" ? "Retry" : "Check now")
                enabled: !Updater.checking
                opacity: enabled ? 1 : 0.4
                onClicked: {
                    if (page.st === "error")
                        Updater.dismissError();
                    Updater.check();
                }
            }
            SettingsBtn {
                host: page.host
                visible: page.st === "available"
                label: "Install"
                accentColor: page.host.accent
                textColor: page.host.crust
                onClicked: Updater.apply()
            }
            SettingsBtn {
                host: page.host
                visible: page.st === "ready"
                label: "Reload shell"
                accentColor: page.host.green
                textColor: page.host.crust
                onClicked: Quickshell.reload(true)
            }
        }
    }

    Rectangle {
        id: progressCard
        Layout.fillWidth: true
        visible: page.st === "applying"
        radius: Radius.outer(page.host.s(8))
        color: Qt.alpha(page.host.surface0, 0.4)
        implicitHeight: progressCol.implicitHeight + page.host.s(24)

        ColumnLayout {
            id: progressCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: page.host.s(14)
            anchors.rightMargin: page.host.s(14)
            spacing: page.host.s(6)

            Text {
                Layout.fillWidth: true
                text: Updater.message !== "" ? Updater.message : "Working"
                font.family: page.host.fontFamily
                font.pixelSize: page.host.s(12)
                color: page.host.text
                elide: Text.ElideRight
            }

            Rectangle {
                id: track
                Layout.fillWidth: true
                Layout.preferredHeight: page.host.s(8)
                radius: page.host.s(4)
                color: page.host.surface0

                Rectangle {
                    height: parent.height
                    radius: parent.radius
                    color: page.tint
                    width: Math.max(parent.radius * 2,
                                    parent.width * Math.max(0, Math.min(1, Updater.progress)))
                    Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                }
            }

            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignRight
                text: (Updater.stepDone > 0 && Updater.stepTotal > 0
                       ? "Step " + Updater.stepDone + " of " + Updater.stepTotal + " · "
                       : "")
                    + Math.round(Math.max(0, Math.min(1, Updater.progress)) * 100) + "%"
                font.family: page.host.fontFamily
                font.pixelSize: page.host.s(11)
                color: page.host.subtext0
            }
        }
    }

    Rectangle {
        id: readyCard
        Layout.fillWidth: true
        visible: page.st === "ready"
        radius: Radius.outer(page.host.s(8))
        color: Qt.alpha(page.host.surface0, 0.4)
        implicitHeight: readyCol.implicitHeight + page.host.s(24)

        ColumnLayout {
            id: readyCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: page.host.s(14)
            anchors.rightMargin: page.host.s(14)
            spacing: page.host.s(4)

            Text {
                Layout.fillWidth: true
                text: "What takes effect"
                font.family: page.host.fontFamily
                font.pixelSize: page.host.s(12)
                font.weight: Font.Bold
                color: page.host.green
            }
            Text {
                Layout.fillWidth: true
                text: "Reload shell above re-reads the whole shell tree — the bar, the panels, "
                    + "the settings you are looking at. Nothing is lost."
                font.family: page.host.fontFamily
                font.pixelSize: page.host.s(11)
                color: page.host.subtext0
                wrapMode: Text.Wrap
            }
            Text {
                Layout.fillWidth: true
                visible: Updater.notes !== ""
                Layout.topMargin: page.host.s(4)
                text: "Not everything went cleanly: " + Updater.notes
                font.family: page.host.fontFamily
                font.pixelSize: page.host.s(11)
                color: page.host.peach
                wrapMode: Text.Wrap
            }
            Text {
                Layout.fillWidth: true
                visible: page.logoutItems.length > 0
                Layout.topMargin: page.host.s(4)
                text: page.logoutItems.length === 1
                    ? "One thing a reload is not enough for — it changes after you log out and back in:"
                    : "These only change after you log out and back in, not on a reload:"
                font.family: page.host.fontFamily
                font.pixelSize: page.host.s(11)
                color: page.host.peach
                wrapMode: Text.Wrap
            }
            Repeater {
                model: page.logoutItems

                delegate: Text {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.leftMargin: page.host.s(10)
                    text: "•  " + modelData
                    font.family: page.host.fontFamily
                    font.pixelSize: page.host.s(11)
                    color: page.host.peach
                    wrapMode: Text.Wrap
                }
            }
            Text {
                Layout.fillWidth: true
                visible: Updater.needsRestart
                text: "A screen-capture permission changed, which the compositor only re-reads for "
                    + "a fresh connection. Restart Quickshell yourself when it next suits you; "
                    + "this page will not kill it out from under your apps."
                font.family: page.host.fontFamily
                font.pixelSize: page.host.s(11)
                color: page.host.peach
                wrapMode: Text.Wrap
            }
        }
    }

    Rectangle {
        id: rootCard
        Layout.fillWidth: true
        visible: page.st === "needs_system"
        radius: Radius.outer(page.host.s(8))
        color: Qt.alpha(page.host.surface0, 0.4)
        implicitHeight: rootCol.implicitHeight + page.host.s(24)

        ColumnLayout {
            id: rootCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: page.host.s(14)
            anchors.rightMargin: page.host.s(14)
            spacing: page.host.s(8)

            Text {
                Layout.fillWidth: true
                text: "Run this yourself"
                font.family: page.host.fontFamily
                font.pixelSize: page.host.s(12)
                font.weight: Font.Bold
                color: page.host.peach
            }

            Rectangle {
                Layout.fillWidth: true
                radius: Radius.inner(page.host.s(6), page.host.s(6))
                color: Qt.alpha(page.host.crust, 0.5)
                implicitHeight: cmd.implicitHeight + page.host.s(16)

                TextEdit {
                    id: cmd
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: page.host.s(10)
                    anchors.rightMargin: page.host.s(10)
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.Wrap
                    textFormat: TextEdit.PlainText
                    text: "" + Updater.rootCommand
                    font.family: "monospace"
                    font.pixelSize: page.host.s(11)
                    color: page.host.text
                    selectionColor: Qt.alpha(page.host.accent, 0.4)
                    selectedTextColor: page.host.text
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: page.host.s(8)

                Text {
                    Layout.fillWidth: true
                    text: "Copying starts a short re-check, so this page catches up once the packages land."
                    font.family: page.host.fontFamily
                    font.pixelSize: page.host.s(10)
                    color: page.host.overlay0
                    wrapMode: Text.Wrap
                }
                SettingsBtn {
                    host: page.host
                    label: "Copy"
                    buttonIcon: "\u{f018f}"
                    accentColor: page.host.peach
                    textColor: page.host.crust
                    onClicked: page.copyRootCommand()
                }
            }
        }
    }

    SettingsHeading {
        host: page.host
        visible: page.st === "available" && page.commits.length > 0
        text: "Changes since " + Updater.installedShort
    }

    Rectangle {
        id: commitsCard
        Layout.fillWidth: true
        visible: page.st === "available" && page.commits.length > 0
        radius: Radius.outer(page.host.s(8))
        color: Qt.alpha(page.host.surface0, 0.4)
        implicitHeight: commitsFlick.height + page.host.s(20)

        Flickable {
            id: commitsFlick
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: page.host.s(14)
            anchors.rightMargin: page.host.s(14)
            anchors.topMargin: page.host.s(10)
            height: Math.min(commitsCol.implicitHeight, page.host.s(240))
            contentHeight: commitsCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height

            ColumnLayout {
                id: commitsCol
                width: commitsFlick.width
                spacing: page.host.s(10)

                Repeater {
                    model: page.commits

                    delegate: ColumnLayout {
                        id: commitRow
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: page.host.s(2)

                        Text {
                            Layout.fillWidth: true
                            text: "" + (commitRow.modelData.subject || "")
                            font.family: page.host.fontFamily
                            font.pixelSize: page.host.s(12)
                            color: page.host.text
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            text: ("" + (commitRow.modelData.short || ""))
                                + "  ·  " + page.shortDate(commitRow.modelData.date)
                            font.family: page.host.fontFamily
                            font.pixelSize: page.host.s(10)
                            color: page.host.subtext0
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }

    SettingsHeading { host: page.host; text: "Checking" }

    SettingsRow {
        host: page.host
        settingId: "update_auto_check"
        searchKeywords: "update auto automatic check fetch origin background periodic badge dot"
        glyph: "\u{f0450}"
        label: "Check for updates automatically"
        desc: "Every few hours, in the background. Only checks — never installs anything"

        SettingsToggle {
            host: page.host
            checked: ShellSettings.value("update.autoCheck", true) !== false
            onToggled: v => ShellSettings.setValue("update.autoCheck", v)
        }
    }

    SettingsHeading { host: page.host; text: "Notifications" }

    SettingsRow {
        host: page.host
        settingId: "update_notify"
        searchKeywords: "update notify notification desktop alert badge dot available upgrade"
        glyph: "\u{f009a}"
        label: "Notify when an update is available"
        desc: "A desktop notification, once per update. The dot on the Update row appears either way"

        SettingsToggle {
            host: page.host
            checked: ShellSettings.value("update.notify", false) === true
            onToggled: v => ShellSettings.setValue("update.notify", v)
        }
    }

    SettingsHeading { host: page.host; text: "Advanced" }

    SettingsRow {
        host: page.host
        visible: Updater.branches.length > 0
        settingId: "update_branch"
        searchKeywords: "update branch track testing beta dev main git source"
        glyph: "\u{f062c}"
        label: "Track a branch"
        desc: Updater.branchOverridden
            ? "Installing will put " + Updater.trackedBranch + "'s code on your machine"
            : "Where updates come from. Change it only to test an unreleased branch"

        SettingsChips {
            host: page.host
            options: Updater.branches
            current: Updater.trackedBranch
            enabled: !Updater.checking && Updater.state !== "applying"
            dropW: page.host.s(220)
            onPicked: name => Updater.setBranch(name)
        }
    }
}
