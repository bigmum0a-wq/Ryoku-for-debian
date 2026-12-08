import QtQuick
import Quickshell
import Quickshell.Io
import Ryoku.Ui
import Ryoku.Ui.Singletons
import ".."
import "../schema/DesktopPage.js" as DesktopSchema
import "../Singletons"
import stage.modules.common as StageCommon

// Desktop: shell reload, notifications, and the clipboard panel. Rendered
// through the shared SchemaPage; the ledger and action bar belong to the shell.
Item {
    id: pg
    property var hub

    readonly property string pTitle: I18n.tr("Desktop")
    readonly property string pEyebrow: I18n.tr("DESKTOP")
    readonly property string pBlurb: I18n.tr("Reload cover") + " · " + I18n.tr("Notifications") + " · " + I18n.tr("Clipboard")
    readonly property string itemsTab: I18n.tr("Items")
    function focusKey(k) { sp.focusKey(k) }


    // ── Clipboard storage ─────────────────────────────────────────────────────
    // What the history occupies, and how to get the space back. The numbers come
    // from the daemon through the Hub backend: it owns the entries and their
    // files, so the size shown here is the size a prune actually frees, and the
    // prune is the same operation the panel's clear runs.
    property var clipStats: null
    property bool clipBusy: false
    property string clipError: ""
    property bool clipEraseConfirm: false

    function humanBytes(n) {
        if (n < 1024)
            return n + " B";
        if (n < 1048576)
            return (n / 1024).toFixed(1) + " KB";
        if (n < 1073741824)
            return (n / 1048576).toFixed(1) + " MB";
        return (n / 1073741824).toFixed(2) + " GB";
    }

    readonly property string storageSize: {
        if (pg.clipError !== "")
            return "";
        return pg.clipStats ? pg.humanBytes(pg.clipStats.bytes) : "";
    }
    readonly property string storageDesc: {
        if (pg.clipError !== "")
            return pg.clipError;
        if (!pg.clipStats)
            return I18n.tr("Measuring what the history holds…");
        return I18n.tr("%1 items · text %2 · images %3")
            .arg(pg.clipStats.items)
            .arg(pg.humanBytes(pg.clipStats.textBytes))
            .arg(pg.humanBytes(pg.clipStats.imageBytes));
    }
    readonly property string weeklyDesc: {
        var when = "";
        if (pg.clipStats && pg.clipStats.lastPrune > 0) {
            var days = Math.floor((Date.now() / 1000 - pg.clipStats.lastPrune) / 86400);
            when = days <= 0
                ? I18n.tr(" Last run today.")
                : I18n.tr(" Last run %1 day(s) ago.").arg(days);
        } else {
            when = I18n.tr(" Has not run yet.");
        }
        return I18n.tr("Drops unstarred items once a week, without asking.") + when;
    }
    readonly property bool pruneWeekly: {
        Settings.revision;
        return Settings.get("clipboard.pruneWeekly") === true;
    }
    function setPruneWeekly(v) { Settings.patch("clipboard.pruneWeekly", v); }

    function loadStorage() {
        if (pg.clipBusy)
            return;
        pg.clipBusy = true;
        clipStatsProc.running = true;
    }
    function pruneHistory() {
        if (pg.clipBusy)
            return;
        pg.clipBusy = true;
        clipPruneProc.running = true;
    }
    function eraseAllHistory() {
        if (!pg.clipEraseConfirm) {
            pg.clipEraseConfirm = true;
            clipEraseConfirmTimer.restart();
            return;
        }
        clipEraseConfirmTimer.stop();
        pg.clipEraseConfirm = false;
        if (pg.clipBusy)
            return;
        pg.clipBusy = true;
        clipEraseProc.running = true;
    }

    Timer {
        id: clipEraseConfirmTimer
        interval: 4000
        onTriggered: pg.clipEraseConfirm = false
    }

    Component.onCompleted: pg.loadStorage()

    // The numbers belong to the Clipboard tab; measuring them is cheap but there
    // is no reason to run it for a page the user is not looking at.
    Connections {
        target: sp
        function onTabChanged() { if (sp.tab === "Clipboard") pg.loadStorage(); }
    }

    Process {
        id: clipStatsProc
        command: ["ryoku-hub", "clipboard", "stats"]
        stdout: StdioCollector { id: clipStatsOut }
        stderr: StdioCollector { id: clipStatsErr }
        onExited: (code) => {
            pg.clipBusy = false;
            if (code !== 0) {
                pg.clipError = clipStatsErr.text.trim()
                    || I18n.tr("Couldn't read the clipboard size: the shell daemon is not answering.");
                return;
            }
            try {
                pg.clipStats = JSON.parse(clipStatsOut.text.trim());
                pg.clipError = "";
            } catch (e) {
                pg.clipError = I18n.tr("Couldn't read the clipboard size.");
            }
        }
    }

    // The prune prints the report it just refreshed, so the row updates from one
    // command instead of two racing ones.
    Process {
        id: clipPruneProc
        command: ["ryoku-hub", "clipboard", "prune"]
        stdout: StdioCollector { id: clipPruneOut }
        stderr: StdioCollector { id: clipPruneErr }
        onExited: (code) => {
            pg.clipBusy = false;
            if (code !== 0) {
                pg.clipError = clipPruneErr.text.trim()
                    || I18n.tr("Couldn't prune the clipboard history.");
                return;
            }
            try {
                pg.clipStats = JSON.parse(clipPruneOut.text.trim());
                pg.clipError = "";
            } catch (e) {
                pg.clipError = I18n.tr("Couldn't read the clipboard size.");
            }
        }
    }
    Process {
        id: clipEraseProc
        command: ["ryoku-hub", "clipboard", "clear-all"]
        stdout: StdioCollector { id: clipEraseOut }
        stderr: StdioCollector { id: clipEraseErr }
        onExited: (code) => {
            pg.clipBusy = false;
            if (code !== 0) {
                pg.clipError = clipEraseErr.text.trim()
                    || I18n.tr("Couldn't erase the complete clipboard history.");
                return;
            }
            try {
                pg.clipStats = JSON.parse(clipEraseOut.text.trim());
                pg.clipError = "";
            } catch (e) {
                pg.clipError = I18n.tr("Couldn't read the clipboard size.");
            }
        }
    }

    SchemaPage {
        id: sp
        anchors.fill: parent
        schema: DesktopSchema.rows
        draft: pg.hub ? pg.hub.draft : null
        defaults: pg.hub ? pg.hub.committed : ({})
        advanced: pg.hub ? pg.hub.advanced : false
        title: pg.pTitle
        eyebrow: pg.pEyebrow
        blurb: pg.pBlurb
        query: pg.hub ? pg.hub.query : ""
        tailTabs: [pg.itemsTab]
        externalReloadCoverError: pg.hub ? pg.hub.reloadCoverCleanupError : ""
        onEdited: (k, v) => { if (pg.hub) pg.hub.edit(k, v); }


        // ── CLIPBOARD STORAGE: what the history holds and how to take the space
        // back. The size is measured by the daemon (the component that owns the
        // entries and their files), so the number and the prune cannot disagree.
        SettingCard {
            id: storageCard
            anchors.left: parent.left
            width: sp.cardWidth
            title: I18n.tr("STORAGE")
            visible: sp.tab === "Clipboard"

            SettingRow {
                anchors.left: parent.left
                anchors.right: parent.right
                label: I18n.tr("History size")
                value: pg.storageSize
                desc: pg.storageDesc
                source: "clipboard history"
            }
            SettingRow {
                anchors.left: parent.left
                anchors.right: parent.right
                divider: true
                label: I18n.tr("Clipboard privacy")
                desc: I18n.tr("History is stored in local user files without encryption. Avoid copying secrets. Clear in the panel keeps starred items; Erase all history below removes them too.")
            }
            SettingRow {
                anchors.left: parent.left
                anchors.right: parent.right
                divider: true
                label: I18n.tr("Prune history")
                desc: I18n.tr("Drops every item you have not starred. Favorites are never pruned.")
                controlWidth: 92
                Btn {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: I18n.tr("PRUNE")
                    armed: !pg.clipBusy
                    onAct: pg.pruneHistory()
                }
            }
            SettingRow {
                anchors.left: parent.left
                anchors.right: parent.right
                divider: true
                label: I18n.tr("Erase all history")
                desc: I18n.tr("Removes every stored item, including starred entries. It does not change the current clipboard selection.")
                controlWidth: 120
                Btn {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: pg.clipEraseConfirm ? I18n.tr("CONFIRM") : I18n.tr("ERASE ALL")
                    armed: !pg.clipBusy
                    onAct: pg.eraseAllHistory()
                }
            }
            SettingRow {
                anchors.left: parent.left
                anchors.right: parent.right
                divider: true
                label: I18n.tr("Prune weekly")
                desc: pg.weeklyDesc
                source: "shell.json"
                controlWidth: 54
                Sw {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    on: pg.pruneWeekly
                    onToggled: (v) => pg.setPruneWeekly(v)
                }
            }
        }

        SettingCard {
            width: sp.cardWidth
            title: I18n.tr("DESKTOP VISIBILITY")
            visible: sp.tab === pg.itemsTab

            SettingRow {
                anchors.left: parent.left
                anchors.right: parent.right
                label: I18n.tr("Files and folders")
                desc: I18n.tr("Hide desktop files and folders while keeping their saved positions")
                controlWidth: filesAndFolders.implicitWidth
                Sw {
                    id: filesAndFolders
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    on: StageCommon.Config.options.background.desktopIcons.showFilesAndFolders !== false
                    onToggled: v => StageCommon.Config.setNestedValue("background.desktopIcons.showFilesAndFolders", v)
                }
            }
            SettingRow {
                anchors.left: parent.left
                anchors.right: parent.right
                divider: true
                label: I18n.tr("Application shortcuts")
                desc: I18n.tr("Hide desktop application shortcuts while preserving their layout")
                controlWidth: applications.implicitWidth
                Sw {
                    id: applications
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    on: StageCommon.Config.options.background.desktopIcons.showApplications !== false
                    onToggled: v => StageCommon.Config.setNestedValue("background.desktopIcons.showApplications", v)
                }
            }
            SettingRow {
                anchors.left: parent.left
                anchors.right: parent.right
                divider: true
                label: I18n.tr("Desktop widgets")
                desc: I18n.tr("Hide widgets without deleting their settings or positions")
                controlWidth: widgets.implicitWidth
                Sw {
                    id: widgets
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    on: StageCommon.Config.options.background.desktopIcons.showDesktopWidgets !== false
                    onToggled: v => StageCommon.Config.setNestedValue("background.desktopIcons.showDesktopWidgets", v)
                }
            }
            SettingRow {
                anchors.left: parent.left
                anchors.right: parent.right
                divider: true
                label: I18n.tr("System monitor widget")
                desc: I18n.tr("Show CPU, memory and graphics activity on the desktop. Use Edit widgets on the desktop to move or style it.")
                controlWidth: systemMonitor.implicitWidth
                Sw {
                    id: systemMonitor
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    on: StageCommon.Config.options.background.widgets.systemMonitor.enable !== false
                    onToggled: v => StageCommon.Config.setNestedValue("background.widgets.systemMonitor.enable", v)
                }
            }
            SettingRow {
                anchors.left: parent.left
                anchors.right: parent.right
                divider: true
                label: I18n.tr("Hidden items stay saved")
                desc: I18n.tr("Adding items to a hidden category keeps it hidden and shows where to make it visible again")
            }
        }
    }

    Connections {
        target: pg.hub
        function onInvalidatePageWork() {
            sp.invalidateReloadCoverImport();
        }
    }
}
