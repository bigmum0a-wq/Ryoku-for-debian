pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import stage.services
import ".."

Singleton {
    id: root

    property var jobs: []
    readonly property bool hasActiveJobs: jobs.length > 0

    // Central formatting helpers
    function formatBytes(bytes) {
        if (bytes <= 0) return "0 B";
        const k = 1024;
        const dm = 1;
        const sizes = ['B', 'KB', 'MB', 'GB', 'TB'];
        const i = Math.floor(Math.log(bytes) / Math.log(k));
        return parseFloat((bytes / Math.pow(k, i)).toFixed(dm)) + ' ' + sizes[i];
    }

    function formatSpeed(bytesPerSec) {
        if (bytesPerSec <= 0) return "";
        return formatBytes(bytesPerSec) + "/s";
    }

    function formatEta(seconds) {
        if (seconds <= 0 || !isFinite(seconds)) return "";
        if (seconds < 60) {
            return Translation.tr("%1s left").arg(Math.ceil(seconds));
        }
        let mins = Math.floor(seconds / 60);
        let secs = Math.ceil(seconds % 60);
        if (mins < 60) {
            return Translation.tr("%1m %2s left").arg(mins).arg(secs);
        }
        let hours = Math.floor(mins / 60);
        let remMins = mins % 60;
        return Translation.tr("%1h %2m left").arg(hours).arg(remMins);
    }

    // Monitor Notifications list for GTK/Nautilus progress hints
    Connections {
        target: Notifications
        function onListChanged() {
            root.scanNotificationsForProgress();
        }
    }

    // Periodically clean up finished jobs
    Timer {
        id: cleanupTimer
        interval: 1000
        repeat: true
        running: root.jobs.some(j => j.state === "completed" || j.state === "failed" || j.state === "cleared")
        onTriggered: {
            let now = Date.now();
            let newJobs = [];
            let changed = false;
            for (let i = 0; i < root.jobs.length; i++) {
                let job = root.jobs[i];
                if (job.state === "completed" || job.state === "failed" || job.state === "cleared") {
                    if (!job.completedTime) {
                        job.completedTime = now;
                        changed = true;
                    }
                    if (now - job.completedTime > 3000) { // Keep complete visible for 3 seconds
                        changed = true;
                        continue;
                    }
                }
                newJobs.push(job);
            }
            if (changed) {
                root.jobs = newJobs;
            }
        }
    }

    /**
     * A long job the shell runs itself - a media download, a speed test - by a stable id.
     *
     * `job` carries what the island draws: `percent`, `message`, `appName`, and optionally
     * `icon` (a Material Symbol for the face), `speedText` and `etaText`. Called again
     * with the same id, it updates the job in place.
     */
    function reportShellJob(id, job) {
        let next = root.jobs.filter(j => !(j.source === "shell" && j.id === id));
        next.push(Object.assign({
            percent: 0,
            message: "",
            appName: "",
            speed: 0,
            processed: 0,
            total: 0,
            unit: "",
            speedText: "",
            progressText: "",
            etaText: ""
        }, job, { id: id, source: "shell", state: "running" }));
        root.jobs = next;
    }

    /**
     * Ends a shell job: "completed" and "failed" linger for the usual few seconds (with
     * `doneText` replacing the message, if given), "cleared" - a cancel - leaves at once.
     */
    function finishShellJob(id, state, doneText) {
        const index = root.jobs.findIndex(j => j.source === "shell" && j.id === id);
        if (index === -1)
            return;
        if (state === "cleared") {
            root.jobs = root.jobs.filter((j, i) => i !== index);
            return;
        }
        let next = root.jobs.slice();
        next[index] = Object.assign({}, next[index], {
            state: state,
            percent: state === "completed" ? 100 : next[index].percent,
            doneText: doneText ?? "",
            completedTime: Date.now()
        });
        root.jobs = next;
    }

    function scanNotificationsForProgress() {
        let now = Date.now();
        let nextJobs = root.jobs.filter(j => j.source !== "notification");
        let changed = false;

        for (let i = 0; i < Notifications.list.length; i++) {
            let notif = Notifications.list[i];
            let hasProgress = notif.notification && notif.notification.hints && notif.notification.hints.value !== undefined;
            if (hasProgress) {
                let val = parseInt(notif.notification.hints.value);
                let job = {
                    id: "notif_" + notif.notificationId,
                    appName: notif.appName || "Notification",
                    appIcon: notif.appIcon || "system-file-manager",
                    percent: val,
                    message: notif.summary || notif.body || "",
                    speed: 0,
                    processed: 0,
                    total: 0,
                    unit: "",
                    state: val >= 100 ? "completed" : "running",
                    source: "notification",
                    speedText: "",
                    progressText: notif.body || ""
                };
                if (job.state === "completed") {
                    job.completedTime = now;
                }
                nextJobs.push(job);
                changed = true;
            }
        }

        if (changed || root.jobs.some(j => j.source === "notification")) {
            root.jobs = nextJobs;
        }
    }
}
