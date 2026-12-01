pragma Singleton
import QtQuick
import Quickshell.Hyprland

// The power modes (power-profiles-daemon or tuned-ppd, through the helper's power.* requests) and what power saver
// changes in the shell and compositor.
QtObject {
    id: root
    // {profiles: [ids], active, tuned, max, maxAvailable}, as power.profiles answers.
    property var profiles: ({
            profiles: [],
            active: ""
        })
    readonly property bool powerSaver: profiles.active === "power-saver"
    function refresh() {
        Backend.request("power.profiles", {}, (r, e) => {
            if (!e)
                profiles = r;
        });
    }
    // Power saver also trims the compositor (blur, shadows, the built-in screen's refresh rate), a moment after the
    // mode or Settings → Power's refresh setting changes.
    readonly property string modeKey: profiles.active && Object.keys(ShellState.settings).length ? profiles.active + "/" + ShellState.setting("saverRefresh") : ""
    onModeKeyChanged: apply.restart()
    property Timer apply: Timer {
        interval: 250
        onTriggered: {
            if (!root.modeKey)
                return;
            Backend.request("power.compositor", {
                saver: root.powerSaver,
                refresh: ShellState.setting("saverRefresh")
            }, (r, e) => {
                if (e)
                    ShellState.message(e.message, "error");
            });
        }
    }
    property Connections helper: Connections {
        target: Backend
        function onReadyChanged() {
            if (Backend.ready)
                root.refresh();
        }
        // A mode chosen anywhere: here, powerprofilesctl, Fn+Q or a battery rule.
        function onEventReceived(name, data) {
            if (name === "power.profile")
                root.profiles = Object.assign({}, root.profiles, {
                    active: data.active
                });
        }
    }
    // A Hyprland config reload restores blur, shadows and refresh rate; reapply power saver over it.
    property Connections hyprlandReload: Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "configreloaded" && root.powerSaver)
                root.apply.restart();
        }
    }
    Component.onCompleted: if (Backend.ready)
        root.refresh()
}
