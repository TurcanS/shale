pragma Singleton
import QtQuick

// Wi-Fi and VPN as the bar and Control show them, through the helper's wifi.* and vpn.* requests (NetworkManager).
QtObject {
    id: root
    property var wifi: ({
            networks: [],
            powered: false,
            state: "Unavailable"
        })
    // False without NetworkManager or a Wi-Fi device; Wi-Fi controls are hidden then.
    readonly property bool wifiAvailable: wifi.available !== false
    // NetworkManager's VPN and WireGuard profiles: [{path, name, kind, state: off | connecting | on | disconnecting}].
    property var vpn: ({available: false, connections: []})
    readonly property var activeVpn: (vpn.connections || []).find(connection => connection.state === "on") || null
    function refresh() {
        Backend.request("wifi.list", {}, (r, e) => {
            if (!e)
                wifi = r;
        });
        refreshVpn();
    }
    function refreshVpn() {
        Backend.request("vpn.list", {}, (r, e) => {
            if (!e)
                vpn = r;
        });
    }
    // Keeps the bar's Wi-Fi state honest without the full-rate polling of Control's Wi-Fi page.
    property Timer statusPoll: Timer {
        // Slower while Wi-Fi is unavailable, so a NetworkManager that starts later is still noticed.
        interval: root.wifiAvailable ? 60000 : 300000
        running: Backend.ready && !ShellState.locked && !(ShellState.panel === "control" && ShellState.detail === "wifi")
        repeat: true
        onTriggered: root.refresh()
    }
    property Connections helper: Connections {
        target: Backend
        function onReadyChanged() {
            if (Backend.ready)
                root.refresh();
        }
    }
    Component.onCompleted: if (Backend.ready)
        root.refresh()
}
