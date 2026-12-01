import QtQuick
import QtQuick.Layouts
import "../core"

// A plain on/off preference on a group.
Toggle {
    property string key: ""
    settingKey: key
    flat: true
    Layout.fillWidth: true
    selected: ShellState.setting(key)
    onClicked: ShellState.setSetting(key, !ShellState.setting(key))
}
