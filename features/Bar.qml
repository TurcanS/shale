import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import "../core"
import "../components" as C

PanelWindow {
    id: barWindow
    required property string outputName
    readonly property bool edge: ShellState.setting("barStyle") === "edge"
    IpcHandler {
        target: "bar-" + barWindow.outputName
        function status(): string {
            return JSON.stringify({control: content.controlActive(""), wifi: content.controlActive("wifi"), audio: content.controlActive("audio"), power: content.controlActive("power"), media: content.controlActive("media"), tray: content.controlActive("tray")});
        }
    }
    anchors {
        top: true
        left: true
        right: true
    }
    // Floating, the bar sits 8 px from the screen edges; ShellState.barBottom must match where it ends.
    margins {
        top: barWindow.edge ? 0 : 8
        left: barWindow.edge ? 0 : 8
        right: barWindow.edge ? 0 : 8
    }
    implicitHeight: 38
    color: "transparent"
    WlrLayershell.namespace: "shale-bar"
    WlrLayershell.layer: WlrLayer.Top
    // Windows keep clear of the bar's height; the compositor adds the top margin to it.
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: implicitHeight
    // Stays mapped under the lock screen: unmapping would hand its space to the windows, and they would all
    // shrink back into place as the session unlocks.
    visible: !(ShellState.setting("hideFullscreen") && content.monitor && content.monitor.hasFullscreen) && ShellState.setting("hiddenOutputs").indexOf(barWindow.outputName) < 0
    BarContent {
        id: content
        anchors.fill: parent
        outputName: barWindow.outputName
        window: barWindow
        tooltip: barTooltip
        trayMenu: menu
        onScreen: barWindow.visible && !ShellState.locked
        opacity: barWindow.arrival
        transform: Translate { y: -(1 - barWindow.arrival) * 14 }
    }
    // Lifts away as the desktop folds into the lock screen, and drops back in just behind the reveal after an unlock.
    property real arrival: 1
    Component.onCompleted: arrival = ShellState.locked ? 0 : 1
    Connections {
        target: ShellState
        function onLockedChanged() {
            arrive.stop();
            leave.stop();
            if (ShellState.locked) {
                leave.restart();
            } else {
                barWindow.arrival = 0;
                arrive.restart();
            }
        }
    }
    NumberAnimation {
        id: leave
        target: barWindow
        property: "arrival"
        to: 0
        duration: Theme.reduced ? 0 : Theme.lowPower ? 140 : 240
        easing.type: Easing.InCubic
    }
    SequentialAnimation {
        id: arrive
        PauseAnimation { duration: Theme.reduced ? 0 : 180 }
        NumberAnimation {
            target: barWindow
            property: "arrival"
            to: 1
            duration: Theme.reduced ? 0 : Theme.lowPower ? 200 : 420
            easing.type: Easing.OutCubic
        }
    }
    TrayMenu {
        id: menu
    }
    C.Tooltip {
        id: barTooltip
        anchor.window: barWindow
    }
    Item {
        id: mediaFallback
        width: 1
        height: 1
    }
    MediaHoverCard {
        bar: barWindow
        button: content.mediaButton || mediaFallback
        buttonHovered: content.mediaHovered && !!content.mediaButton && content.mediaButton.visible && barWindow.visible
    }
}
