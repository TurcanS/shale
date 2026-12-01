pragma Singleton
import QtQuick
import Quickshell

// The wallpaper on each screen: which one is shown, applying a new one (downloading it first when it comes from an
// online source) with the crossfade WallpaperTransition draws, and restoring them when the helper or a screen starts.
QtObject {
    id: root
    // Monitor name -> wallpaper path currently shown.
    property var active: ({})
    // The change being applied: {path, monitor, oldPath}; WallpaperTransition fades from oldPath to path.
    property var change: ({})
    property bool busy: false
    property bool downloading: false
    property string error: ""
    signal saved(var entry)
    signal finished(bool success)
    function refreshActive() {
        Backend.request("wallpaper.active", {}, (r, e) => {
            if (!e)
                active = r.active || {};
        });
    }
    function apply(entry, oldPath, output) {
        if (busy || downloading || !entry) return;
        if (entry.remote) {
            downloading = true;
            error = "";
            const monitor = output || ShellState.screenName || ShellState.targetScreen();
            const provider = entry.provider === "wallpaperscom" ? "wallpaperscom" : "wallhaven";
            Backend.request(provider + ".download", {id: entry.id, url: entry.downloadUrl || "", name: entry.name}, (result, e) => {
                downloading = false;
                if (e) { error = e.message; return; }
                saved(result);
                apply(Object.assign({}, result, {remote: false}), oldPath, monitor);
            });
            return;
        }
        busy = true;
        error = "";
        change = {path: entry.path, monitor: output || ShellState.screenName || ShellState.targetScreen(), oldPath: oldPath || ""};
        fallback.restart();
    }
    // Called once the transition shows the old image (or after a moment without it), so the swap is never seen.
    function commit() {
        if (!busy || !fallback.running) return;
        fallback.stop();
        Backend.request("wallpaper.apply", {path: change.path, monitor: change.monitor}, (r, e) => {
            busy = false;
            error = e ? e.message : "";
            if (!e) {
                const shown = Object.assign({}, active);
                shown[r.monitor || change.monitor] = r.path || change.path;
                active = shown;
            }
            finished(!e);
            if (!e) ShellState.message("Wallpaper applied", "success");
        });
    }
    property Timer fallback: Timer {
        interval: 650
        onTriggered: {
            // A missing/unreadable old image must not prevent applying a new one.
            start();
            root.commit();
        }
    }
    property Timer restore: Timer {
        property int attempts: 0
        interval: 1500
        // Outputs that failed are retried; the others already show their wallpaper and are skipped.
        onTriggered: Backend.request("wallpaper.restore", {}, (r, e) => {
            if ((e || Object.keys(r.failed || {}).length) && ++attempts < 3) restart();
            else root.refreshActive();
        })
    }
    function restoreSoon() {
        restore.attempts = 0;
        restore.restart();
    }
    property Connections helper: Connections {
        target: Backend
        function onReadyChanged() {
            if (!Backend.ready)
                return;
            root.refreshActive();
            root.restoreSoon();
        }
    }
    // A connected output starts without its saved wallpaper; the timer lets the outputs settle.
    property Connections screens: Connections {
        target: Quickshell
        function onScreensChanged() {
            if (Backend.ready)
                root.restoreSoon();
        }
    }
    Component.onCompleted: if (Backend.ready)
        root.refreshActive()
}
