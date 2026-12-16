import QtQuick
import QtQuick.Layouts
import "../core"
import "../services"
import "../components" as C

// Control's Scene module: None and the three Scenes used last in a strip, the rest behind "…", Update when the
// current one was changed by hand, and Save to keep what is on screen as a new Scene.
C.Card {
    id: module
    property bool showAll: false
    property bool naming: false
    readonly property var scene: Scenes.currentScene
    readonly property var others: Scenes.list.filter(s => !Scenes.recent.some(r => r.id === s.id))
    implicitHeight: column.implicitHeight + 20
    ColumnLayout {
        id: column
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        anchors.topMargin: 10
        anchors.bottomMargin: 10
        spacing: 8
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.gapS
            ControlModuleHeader {
                title: "Scene"
                note: Scenes.busy ? "switching…" : Scenes.changed ? "changed · tap " + module.scene.name + " to put it back"
                    : module.scene && module.scene.windows === null ? "save your windows into " + module.scene.name
                    : Scenes.summary(module.scene)
            }
            ControlSmallKey {
                visible: !!module.scene && (Scenes.changed || module.scene.windows === null)
                text: module.scene && module.scene.windows === null ? "Save windows" : "Update"
                hint: module.scene ? "Save what's on screen into " + module.scene.name : ""
                enabled: !Scenes.busy
                onClicked: Scenes.update(module.scene.id)
            }
            ControlSmallKey {
                glyph: "plus"
                text: "Save"
                hint: "Save what's on screen as a new Scene"
                selected: module.naming
                enabled: !Scenes.busy && Scenes.list.length < Scenes.maxScenes
                onClicked: {
                    module.naming = !module.naming;
                    if (module.naming) {
                        nameField.text = "";
                        nameField.forceActiveFocus();
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            C.Segmented {
                Layout.fillWidth: true
                trackColor: Theme.well
                segmentHeight: 32
                enabled: !Scenes.busy
                model: [{key: "", text: "None", hint: "Plain desktop"}].concat(Scenes.recent.map(s => ({key: s.id, text: s.name, hint: Scenes.summary(s)})))
                current: Scenes.recent.some(s => s.id === Scenes.current) || Scenes.current === "" ? Scenes.current : null
                onActivated: key => Scenes.switchTo(key)
            }
            ControlSmallKey {
                visible: module.others.length > 0
                glyph: "more"
                hint: module.showAll ? "Fewer Scenes" : "All Scenes"
                selected: module.showAll || module.others.some(s => s.id === Scenes.current)
                implicitHeight: 32
                onClicked: module.showAll = !module.showAll
            }
        }
        Repeater {
            model: module.showAll ? module.others : []
            C.ListRow {
                required property var modelData
                Layout.fillWidth: true
                text: modelData.name
                subtitle: Scenes.summary(modelData)
                glyph: "window"
                selected: Scenes.current === modelData.id
                enabled: !Scenes.busy
                onClicked: Scenes.switchTo(modelData.id)
            }
        }
        // Naming a new Scene: Enter saves the windows and settings on screen now under that name.
        ColumnLayout {
            visible: module.naming
            Layout.fillWidth: true
            spacing: 4
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                C.Field {
                    id: nameField
                    Layout.fillWidth: true
                    implicitHeight: 34
                    placeholderText: "Name, like Study or Music"
                    maximumLength: 24
                    onAccepted: saveKey.clicked()
                    Keys.onEscapePressed: event => {
                        module.naming = false;
                        event.accepted = true;
                    }
                }
                ControlSmallKey {
                    id: saveKey
                    text: "Save"
                    accent: true
                    implicitHeight: 34
                    enabled: !Scenes.busy && !problem.text
                    onClicked: {
                        if (Scenes.nameProblem(nameField.text, "")) {
                            nameField.shake();
                            return;
                        }
                        Scenes.save(nameField.text, () => module.naming = false);
                    }
                }
            }
            C.Label {
                id: problem
                text: nameField.text.trim() ? Scenes.nameProblem(nameField.text, "") : ""
                visible: text !== ""
                color: Theme.textDim
                font.pixelSize: Theme.small
            }
        }
    }
}
