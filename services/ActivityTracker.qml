import QtQuick
import Quickshell.Wayland
import "../core"
import "." as S

QtObject {
    id: root
    readonly property int idleTimeout: 120
    // Opt-in: nothing is sampled until Activity is turned on.
    readonly property bool enabled: ShellState.setting("activityTracking") === "on"
    onEnabledChanged: {
        if (enabled)
            snapshot(true);
        else
            lastSent = "";
    }
    // What was last sent, so a title change (which also changes the window list) records nothing new.
    property string lastSent: ""
    // The shell's own inhibitor (lid awake, presentation) says nothing about whether you are watching.
    readonly property bool ownInhibitor: ShellState.lidAwake || (ShellState.presentation && !ShellState.locked)
    readonly property bool inhibited: idle.isIdle && !respecting.isIdle && !ownInhibitor
    readonly property bool fullscreenMedia: enabled && S.Services.fullscreen && S.Services.players.some(player => player.isPlaying)
    // `always` sends even an unchanged snapshot: the heartbeat extends the time, and a restarted helper needs one.
    function snapshot(always) {
        if (!Backend.ready || !enabled) return;
        const windows = S.Services.windows.map(window => {
            const ipc = window.lastIpcObject || {};
            return {
                id: window.address || ipc.address || "",
                app: (window.wayland && window.wayland.appId) || ipc.class || ipc.initialClass || ""
            };
        }).filter(window => window.id && window.app);
        const active = S.Services.activeWindow;
        const next = {
            unlocked: !ShellState.locked,
            idle: idle.isIdle,
            idleTimeout: idleTimeout,
            inhibited: inhibited,
            fullscreenMedia: fullscreenMedia,
            windows: windows,
            focused: active ? active.address : ""
        };
        const key = JSON.stringify(next);
        if (!always && key === lastSent) return;
        lastSent = key;
        Backend.request("activity.update", next, () => {});
    }
    // Raw input idleness: no input for two minutes, whatever is playing.
    property IdleMonitor idle: IdleMonitor {
        enabled: root.enabled
        timeout: root.idleTimeout
        respectInhibitors: false
        // Input is reported at once; going idle waits for the inhibitor-aware monitor to agree.
        onIsIdleChanged: isIdle ? root.idleSettle.restart() : root.snapshot()
    }
    // Stays not-idle while an app (a video player or browser) inhibits idle.
    property IdleMonitor respecting: IdleMonitor {
        enabled: root.enabled
        timeout: root.idleTimeout
        respectInhibitors: true
        onIsIdleChanged: root.idle.isIdle ? root.idleSettle.restart() : root.debounce.restart()
    }
    property Timer idleSettle: Timer {
        interval: 1000
        onTriggered: root.snapshot()
    }
    onFullscreenMediaChanged: if (enabled) debounce.restart()
    property Timer debounce: Timer {
        interval: 80
        onTriggered: root.snapshot()
    }
    property Timer heartbeat: Timer {
        interval: 30000
        repeat: true
        running: root.enabled
        onTriggered: root.snapshot(true)
    }
    property Connections windows: Connections {
        enabled: root.enabled
        target: S.Services
        function onWindowsChanged() { root.debounce.restart(); }
        function onActiveWindowChanged() { root.debounce.restart(); }
    }
    property Connections session: Connections {
        target: ShellState
        function onLockedChanged() { root.snapshot(); }
        function onActivitySnapshotRequested() { root.snapshot(true); }
        // Turning tracking on starts once the helper has saved the choice; until then it records nothing.
        function onSettingsSaved() { root.snapshot(true); }
    }
    property Connections helper: Connections {
        target: Backend
        function onReadyChanged() { if (Backend.ready) root.snapshot(true); }
    }
    Component.onCompleted: snapshot(true)
}
