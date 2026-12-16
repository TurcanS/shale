import QtQuick
import QtQuick.Layouts
import "../core"
import "../services"
import "../components" as C

// Settings → Scenes: each saved Scene, what it holds, what happens to its windows when you leave it, and its place
// in the list (the first four have shortcuts, Super + Alt + 1 to 4 unless changed in Settings → Shortcuts). Scenes are made from Control: Save keeps what is on
// screen.
ColumnLayout {
    id: page
    spacing: 8
    // The keys each Scene's shortcut is bound to now ({action: keys}), as Settings → Shortcuts lists them.
    property var bound: ({})
    function refreshKeys() {
        Backend.request("shortcuts.list", {}, (r, e) => {
            if (e)
                return;
            const keys = {};
            for (const item of r.shortcuts)
                keys[item.action] = item.keys;
            bound = keys;
        });
    }
    onVisibleChanged: if (visible)
        refreshKeys()
    function keyText(action) {
        const keys = bound[action] || "";
        return keys ? keys.split(" + ").map(k => ({SUPER: "Super", ALT: "Alt", CTRL: "Ctrl", SHIFT: "Shift"})[k] || k).join(" + ") : "";
    }
    function shortcutText(index) {
        return index < 4 ? keyText("scene " + (index + 1)) : "";
    }
    C.Group {
        C.SettingRow {
            label: "None"
            description: "The plain desktop: switching to it hides the current Scene's windows and changes no settings"
                + (page.keyText("scene none") ? " · " + page.keyText("scene none") : "")
        }
    }
    Repeater {
        model: Scenes.list
        C.Group {
            id: group
            required property var modelData
            required property int index
            property bool confirming: false
            C.SettingRow {
                label: group.modelData.name + (Scenes.current === group.modelData.id ? " · now" : "")
                description: Scenes.summary(group.modelData) + (page.shortcutText(group.index) ? " · " + page.shortcutText(group.index) : "")
                RowLayout {
                    spacing: 6
                    C.Button {
                        glyph: "chevron"
                        rotation: -90
                        hint: "Move " + group.modelData.name + " earlier"
                        flat: true
                        enabled: group.index > 0
                        implicitWidth: 32
                        implicitHeight: 32
                        onClicked: Scenes.move(group.modelData.id, -1)
                    }
                    C.Button {
                        glyph: "chevron"
                        rotation: 90
                        hint: "Move " + group.modelData.name + " later"
                        flat: true
                        enabled: group.index < Scenes.list.length - 1
                        implicitWidth: 32
                        implicitHeight: 32
                        onClicked: Scenes.move(group.modelData.id, 1)
                    }
                    C.Button {
                        text: "Update"
                        hint: "Save what's on screen into " + group.modelData.name
                        enabled: !Scenes.busy
                        onClicked: Scenes.update(group.modelData.id)
                    }
                    C.Button {
                        text: group.confirming ? "Sure?" : "Delete"
                        danger: group.confirming
                        hint: "Delete " + group.modelData.name + "; its hidden windows come back"
                        onClicked: {
                            if (!group.confirming) {
                                group.confirming = true;
                                confirmTimeout.restart();
                                return;
                            }
                            group.confirming = false;
                            Scenes.remove(group.modelData.id);
                        }
                        Timer {
                            id: confirmTimeout
                            interval: 3000
                            onTriggered: group.confirming = false
                        }
                    }
                }
            }
            C.SettingRow {
                label: "Name"
                C.Field {
                    id: nameField
                    implicitWidth: 200
                    implicitHeight: 34
                    text: group.modelData.name
                    maximumLength: 24
                    onEditingFinished: {
                        if (text.trim() === group.modelData.name)
                            return;
                        if (!Scenes.rename(group.modelData.id, text)) {
                            shake();
                            text = group.modelData.name;
                        }
                    }
                }
            }
            C.ChoiceRow {
                label: "When you leave it"
                description: group.modelData.leave === "close" ? "Its apps close, and open again when you come back"
                    : "Its windows keep running out of sight, and come back as they were"
                model: [{key: "hide", text: "Hide"}, {key: "close", text: "Close"}]
                current: group.modelData.leave
                onActivated: key => Scenes.setLeave(group.modelData.id, key)
            }
        }
    }
    C.Label {
        Layout.fillWidth: true
        Layout.topMargin: 4
        wrapMode: Text.WordWrap
        color: Theme.textDim
        font.pixelSize: Theme.small
        text: "Save a new Scene from Control: it keeps the windows on every Page, the power mode, Do not disturb, the sound output, "
            + "the wallpaper and the look. At login, the Scene you were in opens again. Up to " + Scenes.maxScenes + " Scenes."
    }
}
