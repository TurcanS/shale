pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "../core"
import "../components" as C

// Control → Wi-Fi: the switch and Scan, the network in use, the others by strength with their password form, a hidden
// network, and the VPN profiles. The state and requests stay on the Control page (`control`), which keeps them while
// its pages change.
ColumnLayout {
    id: root
    // The Control page this view belongs to: its state, requests and helpers.
    required property var control
    visible: ShellState.detail === "wifi"
    Layout.fillWidth: true
    spacing: 0
    // Network · Wi-Fi: the switch, the current network as an "on" card, then the others by strength.
    C.EmptyState {
        visible: ShellState.detail === "wifi" && !Network.wifiAvailable
        Layout.fillWidth: true
        Layout.topMargin: Theme.gapL
        glyph: "wifi-off"
        title: "Wi-Fi isn't managed here"
        description: (Network.wifi.reason || "") + " Shale controls Wi-Fi through NetworkManager."
    }
    C.Card {
        id: wifiModule
        readonly property var networks: Network.wifi.powered ? Network.wifi.networks || [] : []
        readonly property var current: networks.find(n => n.connected) || null
        // Where the network in use gets its DNS: "" when its profile couldn't be read.
        readonly property string dnsText: {
            const dns = current ? current.dns : null;
            if (!dns)
                return "";
            return ({auto: "Automatic", cloudflare: "Cloudflare", google: "Google"})[dns.mode] || dns.servers.join(", ");
        }
        visible: ShellState.detail === "wifi" && Network.wifiAvailable
        Layout.fillWidth: true
        implicitHeight: wifiColumn.implicitHeight + 24
        ColumnLayout {
            id: wifiColumn
            anchors.fill: parent
            anchors.margins: 12
            spacing: 6
            ControlModuleHeader {
                title: "Wi-Fi"
                large: true
                note: !Network.wifi.powered ? "off" : root.control.pendingMethod === "wifi.power" ? "updating…"
                      : wifiModule.networks.length ? wifiModule.networks.length + (wifiModule.networks.length === 1 ? " network nearby" : " networks nearby")
                      : root.control.busy ? "looking for networks…" : "no networks found"
                Layout.leftMargin: 2
                Layout.bottomMargin: 4
                ControlSmallKey {
                    visible: Network.wifi.powered
                    text: root.control.pendingMethod === "wifi.scan" || root.control.scanTimer.running ? "Scanning…" : "Scan"
                    hint: "Look for networks again"
                    enabled: !root.control.acting && !root.control.scanTimer.running
                    onClicked: root.control.perform("wifi.scan", {}, () => root.control.scanTimer.restart())
                }
                C.Switch {
                    hint: Network.wifi.powered ? "Turn Wi-Fi off" : "Turn Wi-Fi on"
                    selected: Network.wifi.powered
                    enabled: !root.control.acting
                    onClicked: root.control.perform("wifi.power", {powered: !Network.wifi.powered}, () => root.control.refresh())
                }
            }
            // The network in use: a raised key with a filled accent tile, its signal, Disconnect and Forget.
            Rectangle {
                visible: !!wifiModule.current
                Layout.fillWidth: true
                implicitHeight: currentColumn.implicitHeight + 24
                radius: Theme.radiusCard
                color: Theme.raised
                C.Raise {}
                ColumnLayout {
                    id: currentColumn
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 10
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.gapM
                        C.GlyphTile {
                            size: 36
                            glyph: "wifi"
                            selected: true
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            C.Label {
                                text: wifiModule.current ? wifiModule.current.name : ""
                                font.weight: Font.DemiBold
                                Layout.fillWidth: true
                            }
                            C.Label {
                                text: wifiModule.current ? [Math.round(wifiModule.current.signal) + "%", wifiModule.current.band, wifiModule.current.speed ? (wifiModule.current.speed >= 1000 ? (wifiModule.current.speed / 1000).toFixed(1) + " Gb/s" : wifiModule.current.speed + " Mb/s") : ""].filter(part => !!part).join(" · ") : ""
                                color: Theme.mix(Theme.textSecondary, Theme.text, 0.4)
                                font.pixelSize: Theme.small
                                Layout.fillWidth: true
                            }
                        }
                        ControlSmallKey {
                            text: "Disconnect"
                            rest: Theme.keyHover
                            enabled: !root.control.acting
                            onClicked: root.control.perform("wifi.disconnect", {}, () => root.control.refresh())
                        }
                        ControlSmallKey {
                            text: "Forget"
                            hint: "Forget this network"
                            rest: Theme.keyHover
                            enabled: !root.control.acting
                            onClicked: {
                                root.control.dnsPath = "";
                                root.control.forgetPath = wifiModule.current.path;
                            }
                        }
                    }
                    RowLayout {
                        visible: !!wifiModule.current && root.control.forgetPath === wifiModule.current.path
                        Layout.fillWidth: true
                        spacing: Theme.gapS
                        C.Label {
                            text: "Forget saved credentials?"
                            font.pixelSize: Theme.small
                            Layout.fillWidth: true
                        }
                        ControlSmallKey {
                            text: "Cancel"
                            rest: Theme.keyHover
                            onClicked: root.control.forgetPath = ""
                        }
                        C.Button {
                            text: "Forget"
                            danger: true
                            implicitHeight: 28
                            onClicked: root.control.perform("wifi.forget", {path: wifiModule.current.path}, () => {
                                root.control.forgetPath = "";
                                root.control.refresh();
                            })
                        }
                    }
                    // Its DNS, kept with this network only: other networks, and the sign-in pages of café and
                    // campus networks, keep the DNS they give out.
                    RowLayout {
                        visible: wifiModule.dnsText !== "" && root.control.forgetPath !== wifiModule.current.path && root.control.dnsPath !== wifiModule.current.path
                        Layout.fillWidth: true
                        spacing: Theme.gapS
                        C.Label {
                            text: "DNS"
                            color: Theme.mix(Theme.textSecondary, Theme.text, 0.4)
                            font.pixelSize: Theme.small
                        }
                        C.Label {
                            text: wifiModule.dnsText
                            font.pixelSize: Theme.small
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                        ControlSmallKey {
                            text: "Change"
                            hint: "Choose this network's DNS servers"
                            rest: Theme.keyHover
                            enabled: !root.control.acting
                            onClicked: root.control.openDns(wifiModule.current)
                        }
                    }
                    ColumnLayout {
                        visible: !!wifiModule.current && root.control.dnsPath === wifiModule.current.path
                        Layout.fillWidth: true
                        spacing: 6
                        C.Segmented {
                            Layout.fillWidth: true
                            proportional: true
                            segmentHeight: 32
                            trackColor: Qt.rgba(0, 0, 0, 0.25)
                            enabled: !root.control.busy
                            model: [{key: "auto", text: "Automatic", hint: "The DNS this network gives out"},
                                    {key: "cloudflare", text: "Cloudflare", hint: "1.1.1.1 and 1.0.0.1"},
                                    {key: "google", text: "Google", hint: "8.8.8.8 and 8.8.4.4"},
                                    {key: "custom", text: "Custom", hint: "Servers you type in"}]
                            current: root.control.dnsMode
                            onActivated: key => {
                                root.control.dnsMode = key;
                                if (key === "custom")
                                    Qt.callLater(() => dnsField.forceActiveFocus());
                            }
                        }
                        C.Field {
                            id: dnsField
                            visible: root.control.dnsMode === "custom"
                            Layout.fillWidth: true
                            implicitHeight: 34
                            font.pixelSize: Theme.body
                            placeholderText: "Servers, like 9.9.9.9 149.112.112.112"
                            Accessible.name: "DNS servers"
                            enabled: !root.control.busy
                            text: root.control.dnsDraft
                            onTextChanged: root.control.dnsDraft = text
                            onAccepted: root.control.saveDns()
                            Keys.onEscapePressed: event => {
                                root.control.dnsPath = "";
                                event.accepted = true;
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            C.Caption {
                                text: root.control.dnsMode === "auto" ? "Keep this on networks with a sign-in page."
                                      : root.control.dnsMode === "custom" ? "IPv4 or IPv6, separated by spaces."
                                      : "Encrypted where the network allows it."
                                color: Theme.mix(Theme.textSecondary, Theme.text, 0.4)
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }
                            ControlSmallKey {
                                text: "Cancel"
                                rest: Theme.keyHover
                                enabled: !root.control.busy
                                onClicked: root.control.dnsPath = ""
                            }
                            ControlSmallKey {
                                accent: true
                                text: root.control.pendingMethod === "wifi.dns" ? "Saving…" : "Save"
                                enabled: !root.control.busy && (root.control.dnsMode !== "custom" || root.control.dnsDraft.trim() !== "")
                                onClicked: root.control.saveDns()
                            }
                        }
                    }
                }
            }
            Repeater {
                model: wifiModule.networks.filter(n => !n.connected)
                Rectangle {
                    id: networkRow
                    required property var modelData
                    readonly property bool secured: modelData.type !== "open"
                    readonly property bool asking: !!root.control.selectedNetwork && root.control.selectedNetwork.path === modelData.path
                    Layout.fillWidth: true
                    implicitHeight: networkColumn.implicitHeight
                    radius: Theme.radiusKey
                    color: asking ? Theme.mix(Theme.module, Theme.text, 0.04) : "transparent"
                    ColumnLayout {
                        id: networkColumn
                        width: parent.width
                        spacing: 0
                        C.Button {
                            id: networkKey
                            Layout.fillWidth: true
                            implicitHeight: 42
                            leftPadding: 10
                            rightPadding: 6
                            cornerRadius: Theme.radiusKey
                            hint: networkRow.modelData.name
                            enabled: !root.control.acting
                            Accessible.name: networkRow.modelData.name + (networkRow.secured ? ", secured" : ", open") + ", " + Math.round(networkRow.modelData.signal) + "% signal"
                            onClicked: {
                                const network = networkRow.modelData;
                                if (networkRow.asking)
                                    root.control.cancelPassword();
                                else if (!networkRow.secured || network.saved)
                                    root.control.perform("wifi.connect", {path: network.path}, () => root.control.refresh());
                                else {
                                    root.control.passwordDraft = "";
                                    root.control.passwordVisible = false;
                                    root.control.selectedNetwork = network;
                                }
                            }
                            background: Rectangle {
                                radius: networkKey.cornerRadius
                                color: networkKey.wash
                                opacity: networkKey.enabled && (networkKey.hovered || networkKey.down || networkKey.visualFocus) ? 1 : 0
                                Behavior on opacity {
                                    NumberAnimation {
                                        duration: Theme.fast
                                    }
                                }
                            }
                            contentItem: RowLayout {
                                spacing: Theme.gapM
                                ControlSignalIcon {
                                    bars: root.control.signalBars(networkRow.modelData.signal)
                                }
                                C.Label {
                                    text: networkRow.modelData.name
                                    Layout.fillWidth: true
                                }
                                C.Label {
                                    text: [networkRow.modelData.saved ? "saved" : networkRow.secured ? "" : "open", networkRow.modelData.band || ""].filter(part => !!part).join(" · ")
                                    visible: text !== ""
                                    color: Theme.textDim
                                    font.pixelSize: Theme.small
                                }
                                C.Label {
                                    text: Math.round(networkRow.modelData.signal) + "%"
                                    color: Theme.textDim
                                    font.family: Theme.mono
                                    font.pixelSize: Theme.caption
                                    font.features: {"tnum": 1}
                                }
                                C.Icon {
                                    visible: networkRow.secured
                                    name: "lock"
                                    size: 13
                                    color: Theme.textDim
                                }
                                C.Button {
                                    visible: !!networkRow.modelData.saved
                                    glyph: "trash"
                                    flat: true
                                    hint: "Forget network"
                                    implicitWidth: 28
                                    implicitHeight: 28
                                    onClicked: root.control.forgetPath = networkRow.modelData.path
                                }
                            }
                        }
                        // The password opens inline under the network.
                        Loader {
                            Layout.fillWidth: true
                            Layout.leftMargin: 40
                            Layout.rightMargin: 10
                            Layout.bottomMargin: 10
                            active: networkRow.asking
                            visible: active
                            sourceComponent: passwordForm
                        }
                        RowLayout {
                            visible: root.control.forgetPath === networkRow.modelData.path
                            Layout.fillWidth: true
                            Layout.leftMargin: 40
                            Layout.rightMargin: 6
                            Layout.bottomMargin: 6
                            spacing: Theme.gapS
                            C.Label {
                                text: "Forget saved credentials?"
                                font.pixelSize: Theme.small
                                Layout.fillWidth: true
                            }
                            ControlSmallKey {
                                text: "Cancel"
                                onClicked: root.control.forgetPath = ""
                            }
                            C.Button {
                                text: "Forget"
                                danger: true
                                implicitHeight: 28
                                onClicked: root.control.perform("wifi.forget", {path: networkRow.modelData.path}, () => {
                                    root.control.forgetPath = "";
                                    root.control.refresh();
                                })
                            }
                        }
                    }
                }
            }
            C.Label {
                visible: wifiModule.networks.some(network => network.type === "8021x")
                text: "Enterprise networks use existing NetworkManager profiles. Configure new enterprise credentials externally."
                color: Theme.textDim
                font.pixelSize: Theme.small
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                Layout.leftMargin: 2
            }
            // A network that doesn't announce its name: typed in, with its password or none.
            ControlSmallKey {
                visible: Network.wifi.powered && !root.control.hiddenOpen
                text: "Join a hidden network"
                glyph: "plus"
                Layout.topMargin: 2
                onClicked: {
                    root.control.hiddenOpen = true;
                    hiddenName.forceActiveFocus();
                }
            }
            ColumnLayout {
                id: hiddenForm
                visible: root.control.hiddenOpen
                Layout.fillWidth: true
                Layout.topMargin: 2
                spacing: 6
                function join() {
                    if (root.control.busy || hiddenName.text.trim() === "")
                        return;
                    root.control.perform("wifi.hidden", {ssid: hiddenName.text.trim(), password: hiddenPassword.text}, () => {
                        hiddenName.text = "";
                        hiddenPassword.text = "";
                        root.control.hiddenOpen = false;
                        root.control.refresh();
                    });
                }
                C.Field {
                    id: hiddenName
                    Layout.fillWidth: true
                    implicitHeight: 34
                    font.pixelSize: Theme.body
                    placeholderText: "Network name"
                    Accessible.name: "Hidden network name"
                    onAccepted: hiddenPassword.forceActiveFocus()
                    Keys.onEscapePressed: event => {
                        root.control.hiddenOpen = false;
                        event.accepted = true;
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    C.Field {
                        id: hiddenPassword
                        Layout.fillWidth: true
                        implicitHeight: 34
                        font.pixelSize: Theme.body
                        placeholderText: "Password, or empty if open"
                        Accessible.name: "Hidden network password"
                        echoMode: TextInput.Password
                        onAccepted: hiddenForm.join()
                        Keys.onEscapePressed: event => {
                            root.control.hiddenOpen = false;
                            event.accepted = true;
                        }
                    }
                    ControlSmallKey {
                        text: "Cancel"
                        implicitHeight: 34
                        enabled: !root.control.busy
                        onClicked: root.control.hiddenOpen = false
                    }
                    C.Button {
                        accent: true
                        text: root.control.busy && root.control.pendingMethod === "wifi.hidden" ? "Joining…" : "Join"
                        implicitHeight: 34
                        cornerRadius: 9
                        labelSize: Theme.label
                        enabled: !root.control.busy && hiddenName.text.trim() !== ""
                        onClicked: hiddenForm.join()
                    }
                }
            }
            // NetworkManager's VPN and WireGuard profiles; new ones are made in nm-connection-editor or nmcli.
            Flow {
                visible: (Network.vpn.connections || []).length > 0
                Layout.fillWidth: true
                Layout.topMargin: 4
                spacing: 6
                Repeater {
                    model: Network.vpn.connections || []
                    C.Chip {
                        required property var modelData
                        readonly property bool pending: root.control.busy && root.control.pendingVpn === modelData.path
                        readonly property string kind: modelData.kind === "wireguard" ? "WireGuard" : modelData.kind === "openvpn" ? "OpenVPN" : modelData.kind || ""
                        glyph: "shield"
                        rest: Theme.key
                        text: "VPN · " + modelData.name + (pending || modelData.state === "connecting" || modelData.state === "disconnecting" ? " · …" : "")
                        hint: (pending ? (modelData.state === "on" ? "Disconnecting…" : "Connecting… Enter any password NetworkManager asks for")
                               : ({on: "Connected", connecting: "Connecting…", disconnecting: "Disconnecting…"})[modelData.state] || "Off") + (kind ? " · " + kind : "")
                        selected: modelData.state !== "off"
                        enabled: !root.control.acting
                        Accessible.role: Accessible.CheckBox
                        Accessible.checkable: true
                        Accessible.checked: selected
                        onClicked: {
                            root.control.pendingVpn = modelData.path;
                            root.control.perform(modelData.state === "off" ? "vpn.connect" : "vpn.disconnect", {path: modelData.path}, () => Network.refreshVpn());
                        }
                    }
                }
            }
            C.Caption {
                visible: root.control.busy && root.control.pendingMethod === "vpn.connect"
                text: "Connecting… Enter any password NetworkManager asks for"
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                Layout.leftMargin: 2
            }
        }
    }

    Component {
        id: passwordForm
        RowLayout {
            spacing: 6
            Component.onCompleted: passwordField.forceActiveFocus()
            C.Field {
                id: passwordField
                Layout.fillWidth: true
                implicitHeight: 34
                font.pixelSize: Theme.body
                placeholderText: "Password"
                Accessible.name: "Password for " + (root.control.selectedNetwork ? root.control.selectedNetwork.name : "Wi-Fi")
                echoMode: root.control.passwordVisible ? TextInput.Normal : TextInput.Password
                text: root.control.passwordDraft
                onTextChanged: root.control.passwordDraft = text
                onAccepted: root.control.connectSelected()
                Keys.onEscapePressed: event => {
                    if (root.control.busy) {
                        event.accepted = false;
                        return;
                    }
                    root.control.cancelPassword();
                    event.accepted = true;
                }
                background: Rectangle {
                    radius: 9
                    color: Theme.well
                    border.width: 1
                    border.color: passwordField.activeFocus ? Theme.accentLine : Theme.edge
                    Behavior on border.color {
                        ColorAnimation {
                            duration: Theme.fast
                        }
                    }
                }
            }
            C.Button {
                glyph: root.control.passwordVisible ? "eye-off" : "eye"
                flat: true
                hint: root.control.passwordVisible ? "Hide password" : "Show password"
                implicitWidth: 34
                implicitHeight: 34
                onClicked: root.control.passwordVisible = !root.control.passwordVisible
            }
            C.Button {
                accent: true
                text: root.control.busy ? "Joining…" : "Join"
                implicitHeight: 34
                cornerRadius: 9
                labelSize: Theme.label
                enabled: !root.control.busy && !!root.control.selectedNetwork
                onClicked: root.control.connectSelected()
            }
        }
    }
}
