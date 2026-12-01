import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import "../core"
import "../core/paths.js" as Paths
import "../components" as C

// Settings → Power: the power mode, the lid, the refresh rate in power saver and how the battery charges. Control →
// Power has the battery's charge and time left.
ColumnLayout {
    id: root
    spacing: 8
    // The laptop battery's charge controls (battery.charge); {battery: false} on a desktop.
    property var charge: ({})
    property bool changing: false
    readonly property bool chargeShown: charge.battery === true && ((charge.modes || []).length > 0 || typeof charge.limit === "number")
    Component.onCompleted: {
        ShellState.refreshProfiles();
        loadCharge();
    }
    function loadCharge() {
        Backend.request("battery.charge", {}, (r, e) => {
            if (!e)
                root.charge = r;
        });
    }
    // One change at a time; the helper asks for a password only when the polkit rule is missing.
    function setCharge(change) {
        changing = true;
        Backend.request("battery.setCharge", change, (r, e) => {
            changing = false;
            if (e) {
                ShellState.message(e.message, "error");
                root.loadCharge();
            } else {
                root.charge = r;
            }
        });
    }
    C.Group {
        C.ChoiceRow {
            readonly property var modes: ShellState.profiles.profiles || []
            label: "Power mode"
            description: modes.length ? "Until you change it; battery rules may switch it" : "Unavailable on this computer"
            enabled: modes.length > 0
            model: modes.map(mode => ({key: mode, text: ({"power-saver": "Saver", "balanced": "Balanced", "performance": "Performance"})[mode] || mode}))
            current: ShellState.profiles.active || ""
            onActivated: key => Backend.request("power.set", {profile: key}, (r, e) => {
                if (e)
                    ShellState.message(e.message, "error");
                else
                    ShellState.profiles = r;
            })
        }
        C.Toggle {
            visible: Backend.capabilities.lid === true
            Layout.fillWidth: true
            flat: true
            text: "Stay awake with the lid closed"
            description: "For an external screen; until you turn it off or log out"
            selected: ShellState.lidAwake
            enabled: !ShellState.lidBusy
            onClicked: ShellState.toggleLidAwake()
        }
        C.SettingToggle {
            visible: Backend.capabilities.builtinPanel !== false
            text: "Lower refresh rate in power saver"
            description: "The built-in screen drops to its lowest refresh rate"
            key: "saverRefresh"
            fallback: true
        }
        C.OpenRow {
            label: "Battery"
            description: "Charge, time left and the power modes in Control"
            action: "Open"
            glyph: "battery"
            onOpened: {
                ShellState.open("control");
                ShellState.detail = "power";
            }
        }
    }
    C.SectionHeader {
        visible: root.chargeShown
        text: "Charging"
    }
    C.Group {
        visible: root.chargeShown
        C.ChoiceRow {
            readonly property var modes: root.charge.modes || []
            readonly property var names: ({"Standard": "Standard", "Long_Life": "Long life", "Fast": "Fast", "Adaptive": "Adaptive", "Trickle": "Trickle"})
            readonly property var notes: ({
                "Standard": "Charges to full at the usual speed",
                "Long_Life": "Stops short of full so the battery wears slower; for a laptop that's mostly plugged in",
                "Fast": "Charges to full sooner; the battery runs warmer",
                "Adaptive": "The firmware learns when you usually unplug and charges to full by then",
                "Trickle": "Charges slowly, for a laptop that stays plugged in"
            })
            visible: modes.length > 0
            stacked: modes.length > 3
            label: "Charging mode"
            description: notes[root.charge.mode] || "Your charging limit is in use"
            enabled: root.charge.ready === true && !root.changing
            model: modes.map(mode => ({key: mode, text: names[mode] || mode}))
            current: root.charge.mode || ""
            onActivated: key => {
                if (key !== root.charge.mode)
                    root.setCharge({mode: key});
            }
        }
        C.ChoiceRow {
            visible: typeof root.charge.limit === "number"
            label: "Stop charging at"
            description: [60, 70, 80, 90, 100].indexOf(root.charge.limit) === -1 ? "Now " + root.charge.limit + "%, set elsewhere"
                : root.charge.limit < 100 ? "Charging starts again a little below this; a lower level slows battery wear"
                : "Charges all the way"
            enabled: root.charge.ready === true && !root.changing
            model: [60, 70, 80, 90].map(level => ({key: level, text: level + "%"})).concat([{key: 100, text: "Full"}])
            current: root.charge.limit
            onActivated: key => {
                if (key !== root.charge.limit)
                    root.setCharge({limit: key});
            }
        }
    }
    // The controls need a small root helper; the installer lives in the Shale repository.
    C.Label {
        id: chargeHint
        readonly property string script: Paths.localPath(Qt.resolvedUrl("../scripts/install-battery.py"))
        property bool scriptFound: false
        visible: root.chargeShown && root.charge.ready === false
        function probe() {
            if (visible && !scriptFound && !scriptProbe.running)
                scriptProbe.running = true;
        }
        onVisibleChanged: probe()
        text: "To change these, run once: " + (scriptFound
            ? "sudo python3 " + (/^[\w\/.+-]+$/.test(script) ? script : "'" + script.replace(/'/g, "'\\''") + "'") + " --apply"
            : "sudo python3 \"$PWD/scripts/install-battery.py\" --apply from the Shale repository")
        color: Theme.textMuted
        font.pixelSize: Theme.small
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
        Process {
            id: scriptProbe
            command: ["test", "-f", chargeHint.script]
            onExited: code => chargeHint.scriptFound = code === 0
        }
    }
}
