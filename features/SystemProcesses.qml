import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../core"
import "../components" as C
import "../core/format.js" as Format

// System monitor's Processes page: every process in a table you can search, sort by any column and group by app, the
// picked one's details under it, and End / Force quit. Gets the page as `system` (System.qml), which samples every
// process while this shows and keeps the ordering, End and Force quit. Rows are keyed by process and slide to their
// places; near-ties keep their order, and the order holds while the pointer is over the table or an End waits.
FocusScope {
    id: page
    required property var system
    // "cpu", "memory", "disk", "name" or "pid" (the count of processes while grouped).
    property string sort: "cpu"
    property bool grouped: false
    property string query: ""
    // The table's rows by key, as last arranged; the picked process's details from the helper.
    property var rowMap: ({})
    property var details: null
    property int detailGeneration: 0
    readonly property var picked: rowMap[system.picked] || null
    readonly property bool held: tableHover.hovered || system.armed !== ""
    readonly property int shown: tableModel.count
    readonly property int total: system.processes.length
    readonly property var blank: ({key: "", name: "", pid: 0, count: 1, cpu: 0, memory: 0, disk: null, user: "", own: false, protected: true, endable: false, members: []})

    onHeldChanged: if (!held) arrange(false)
    onSortChanged: arrange(true)
    onGroupedChanged: {
        system.picked = "";
        arrange(true);
    }
    onQueryChanged: arrange(true)
    Component.onCompleted: {
        arrange(true);
        revealPicked();
        fetchDetails();
    }
    Connections {
        target: page.system
        function onSampleChanged() {
            page.arrange(false);
        }
        function onPickedChanged() {
            page.details = null;
            page.fetchDetails();
        }
    }

    // A process's disk traffic (read and written, bytes a second), or null where the kernel won't say.
    function diskOf(process) {
        return process.read === null || process.read === undefined ? null : process.read + process.write;
    }
    // The table's rows: each listed process, or one per program name, matching the search (name, PID or user).
    function buildRows() {
        const term = query.trim().toLowerCase();
        let list = system.processes;
        if (term !== "")
            list = list.filter(process => process.name.toLowerCase().indexOf(term) >= 0 || String(process.pid).indexOf(term) === 0
                                          || (process.user || "").toLowerCase() === term);
        if (!grouped)
            return list.map(process => ({key: system.processKey(process), name: process.name, pid: process.pid, count: 1, cpu: process.cpu,
                                         memory: process.memory, disk: diskOf(process), user: process.user || "", own: process.own,
                                         protected: process.protected, endable: process.own && !process.protected, state: process.state,
                                         threads: process.threads, members: [process]}));
        const groups = {};
        for (const process of list) {
            const group = groups[process.name] || (groups[process.name] = {key: "g:" + process.name, name: process.name, pid: process.pid, count: 0,
                                                                         cpu: 0, memory: 0, disk: null, user: process.user || "", own: true,
                                                                         protected: false, endable: false, members: []});
            group.count++;
            group.cpu += process.cpu;
            group.memory += process.memory;
            const disk = diskOf(process);
            if (disk !== null)
                group.disk = (group.disk || 0) + disk;
            group.own = group.own && process.own;
            group.protected = group.protected || process.protected;
            group.endable = group.endable || process.own && !process.protected;
            // An app run by several users shows no one user.
            if ((process.user || "") !== group.user)
                group.user = "";
            group.pid = Math.min(group.pid, process.pid);
            group.members.push(process);
        }
        return Object.keys(groups).map(name => {
            const group = groups[name];
            group.cpu = Math.round(group.cpu * 10) / 10;
            return group;
        });
    }
    function valueFor(key) {
        return key === "memory" ? row => row.memory : key === "disk" ? row => row.disk || 0 : row => row.cpu;
    }
    // Numbers that count as a tie for each sort: half a CPU point, 4 MB, 16 KB a second.
    function floorFor(key) {
        return key === "memory" ? 4194304 : key === "disk" ? 16384 : 0.5;
    }
    // Orders the rows and brings the table to them; `fresh` starts the order over (a new sort, search or grouping).
    function arrange(fresh) {
        const rows = buildRows();
        const map = {};
        rows.forEach(row => map[row.key] = row);
        rowMap = map;
        const keyOf = row => row.key;
        const previous = fresh ? [] : tableModel.keys;
        let order;
        if (held && !fresh)
            order = system.heldOrder(rows, keyOf, previous);
        else if (sort === "name")
            order = rows.slice().sort((a, b) => a.name.localeCompare(b.name) || a.pid - b.pid);
        else if (sort === "pid" && grouped)
            order = rows.slice().sort((a, b) => b.count - a.count || a.name.localeCompare(b.name));
        else if (sort === "pid")
            order = rows.slice().sort((a, b) => a.pid - b.pid);
        else
            order = system.stableOrder(rows, keyOf, valueFor(sort), previous, floorFor(sort));
        system.syncModel(tableModel, order.map(keyOf));
    }
    ListModel {
        id: tableModel
        property var keys: []
    }

    // The picked process's command line, owner, parent and so on; asked again every two seconds while picked.
    function fetchDetails() {
        const entry = picked;
        if (!entry || entry.count !== 1) {
            details = null;
            return;
        }
        const request = ++detailGeneration;
        const process = entry.members[0];
        Backend.request("system.process", {pid: process.pid, start: process.start}, (result, failure) => {
            if (!page || request !== page.detailGeneration)
                return;
            page.details = failure ? null : result;
        }, {owner: page});
    }
    Timer {
        interval: 2000
        repeat: true
        running: !!page.picked && page.picked.count === 1
        onTriggered: page.fetchDetails()
    }
    function pick(index) {
        if (index < 0 || index >= tableModel.count)
            return;
        system.picked = tableModel.keys[index];
        table.positionViewAtIndex(index, ListView.Contain);
    }
    function revealPicked() {
        const index = tableModel.keys.indexOf(system.picked);
        if (index >= 0)
            table.positionViewAtIndex(index, ListView.Center);
    }
    function endPicked(force) {
        const entry = picked;
        if (!entry || !entry.endable)
            return;
        if (entry.count === 1)
            system.end(entry.members[0], force);
        else
            system.endAll(entry.members, entry.key);
    }
    function stateWord(state) {
        return ({R: "Running", S: "Sleeping", D: "Waiting on disk", T: "Stopped", t: "Stopped", I: "Idle", Z: "Exited", X: "Exited"})[state] || "";
    }
    // Keys from System.qml while this page shows: arrows pick, Delete ends (Shift+Delete force quits), Ctrl+F or /
    // finds, Escape clears the search, then the pick, then closes the panel.
    function handleKey(event) {
        const index = tableModel.keys.indexOf(system.picked);
        const step = Math.max(1, Math.floor(table.height / 36));
        if (event.key === Qt.Key_Down || event.key === Qt.Key_Up) {
            pick(index < 0 ? 0 : index + (event.key === Qt.Key_Down ? 1 : -1));
        } else if (event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp) {
            pick(Math.max(0, Math.min(tableModel.count - 1, (index < 0 ? 0 : index) + (event.key === Qt.Key_PageDown ? step : -step))));
        } else if (event.key === Qt.Key_Home || event.key === Qt.Key_End) {
            pick(event.key === Qt.Key_Home ? 0 : tableModel.count - 1);
        } else if (event.key === Qt.Key_Delete) {
            endPicked(!!(event.modifiers & Qt.ShiftModifier));
        } else if (event.key === Qt.Key_Slash || event.key === Qt.Key_F && (event.modifiers & Qt.ControlModifier)) {
            search.forceActiveFocus();
        } else if (event.key === Qt.Key_Escape && (query !== "" || system.picked !== "")) {
            if (query !== "")
                search.text = "";
            else
                system.picked = "";
        } else {
            return;
        }
        event.accepted = true;
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // Find, group, and how busy the whole machine is.
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            C.Field {
                id: search
                placeholderText: "Find a process, PID or user"
                implicitHeight: 36
                Layout.preferredWidth: 300
                onTextChanged: page.query = text
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) {
                        if (text !== "")
                            text = "";
                        page.system.forceActiveFocus();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        page.system.forceActiveFocus();
                        page.pick(0);
                        event.accepted = true;
                    }
                }
            }
            C.Chip {
                text: "Group by app"
                glyph: "grid"
                selected: page.grouped
                hint: "One row per program, with its processes added up"
                Accessible.checkable: true
                Accessible.checked: page.grouped
                onClicked: page.grouped = !page.grouped
            }
            C.Label {
                text: page.query !== "" ? page.shown + " of " + (page.grouped ? Object.keys(page.rowMap).length : page.total) + (page.grouped ? " apps" : " processes")
                      : page.shown + (page.grouped ? " apps · " + page.total + " processes" : " processes")
                color: Theme.textDim
                font.pixelSize: Theme.small
                font.features: ({"tnum": 1})
                elide: Text.ElideNone
            }
            Item { Layout.fillWidth: true }
            // The whole machine, for scale beside each row.
            C.Label {
                readonly property var s: page.system.sample
                text: s ? "CPU " + page.system.percent(s.cpu.usage) + " · Memory " + page.system.bytesOf(s.memory.used, s.memory.total) : ""
                color: Theme.textSecondary
                font.pixelSize: Theme.small
                font.features: ({"tnum": 1})
                elide: Text.ElideNone
            }
        }

        C.Card {
            Layout.fillWidth: true
            Layout.fillHeight: true
            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                anchors.topMargin: 8
                anchors.bottomMargin: 8
                spacing: 4

                // Column heads: each sorts the table; numbers busiest first, names and PIDs in order.
                RowLayout {
                    id: heads
                    Layout.fillWidth: true
                    Layout.preferredHeight: 28
                    Layout.leftMargin: 8
                    Layout.rightMargin: 8
                    spacing: 12
                    component Head: C.Button {
                        id: head
                        property string key: ""
                        property bool alignRight: true
                        readonly property bool on: page.sort === key
                        flat: true
                        implicitHeight: 24
                        padding: 2
                        foreground: on || hovered || visualFocus ? Theme.text : Theme.textDim
                        hint: "Sort by " + text.toLowerCase()
                        Accessible.checkable: true
                        Accessible.checked: on
                        onClicked: page.sort = key
                        contentItem: C.Label {
                            text: head.text + (head.on ? (head.key === "name" || head.key === "pid" && !page.grouped ? " ↑" : " ↓") : "")
                            font.pixelSize: Theme.small
                            font.weight: Font.DemiBold
                            color: head.foreground
                            horizontalAlignment: head.alignRight ? Text.AlignRight : Text.AlignLeft
                        }
                    }
                    Item { Layout.preferredWidth: 22 }
                    Head { key: "name"; text: page.grouped ? "App" : "Name"; alignRight: false; Layout.fillWidth: true }
                    C.Label {
                        text: "Order held"
                        opacity: page.held && ["cpu", "memory", "disk"].indexOf(page.sort) >= 0 ? 1 : 0
                        color: Theme.textFaint
                        font.pixelSize: Theme.caption
                        Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                    }
                    Head { key: "pid"; text: page.grouped ? "Count" : "PID"; Layout.preferredWidth: 64 }
                    C.Label {
                        text: "User"
                        color: Theme.textDim
                        font.pixelSize: Theme.small
                        font.weight: Font.DemiBold
                        Layout.preferredWidth: 72
                    }
                    Head { key: "cpu"; text: "CPU"; Layout.preferredWidth: 86 }
                    Head { key: "memory"; text: "Memory"; Layout.preferredWidth: 86 }
                    Head { key: "disk"; text: "Disk"; Layout.preferredWidth: 92 }
                }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: Theme.separator
                }

                ListView {
                    id: table
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 2
                    model: tableModel
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: C.ScrollBar {}
                    Accessible.role: Accessible.Table
                    Accessible.name: "Processes"
                    // The busiest CPU figure in view sets the length of every row's CPU bar.
                    readonly property real cpuTop: {
                        let top = 5;
                        for (const key in page.rowMap)
                            top = Math.max(top, page.rowMap[key].cpu);
                        return top;
                    }
                    HoverHandler {
                        id: tableHover
                    }
                    move: Transition {
                        NumberAnimation { properties: "y"; duration: Theme.reduced ? 0 : Theme.lowPower ? 140 : 240; easing.type: Easing.OutCubic }
                    }
                    displaced: Transition {
                        NumberAnimation { properties: "y"; duration: Theme.reduced ? 0 : Theme.lowPower ? 140 : 240; easing.type: Easing.OutCubic }
                    }
                    add: Transition {
                        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.reduced ? 0 : Theme.fast }
                    }
                    delegate: Rectangle {
                        id: row
                        required property string key
                        required property int index
                        readonly property var entry: page.rowMap[key] || page.blank
                        readonly property bool isPicked: page.system.picked === key
                        readonly property bool going: entry.members.some(member => !!page.system.ending[page.system.processKey(member)])
                        width: table.width
                        height: 34
                        radius: 8
                        color: isPicked ? Theme.raised : rowArea.containsMouse ? Theme.mix(Theme.module, Theme.text, 0.05) : "transparent"
                        opacity: going ? 0.5 : 1
                        Behavior on color { ColorAnimation { duration: Theme.fast } }
                        Accessible.role: Accessible.Row
                        Accessible.name: entry.name + ", " + entry.cpu.toFixed(1) + "% CPU, " + page.system.bytes(entry.memory)
                        Accessible.selected: isPicked
                        C.Raise {
                            shown: row.isPicked
                        }
                        MouseArea {
                            id: rowArea
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton
                            onClicked: {
                                page.system.picked = row.isPicked ? "" : row.key;
                                page.system.forceActiveFocus();
                            }
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 12
                            Rectangle {
                                Layout.preferredWidth: 22
                                Layout.preferredHeight: 22
                                radius: 6
                                color: row.isPicked ? Theme.accent : Theme.keyTile
                                C.Label {
                                    anchors.centerIn: parent
                                    text: row.entry.name.charAt(0).toUpperCase()
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: row.isPicked ? Theme.accentInk : Theme.textSecondary
                                }
                            }
                            C.Label {
                                text: row.entry.name + (row.going ? " · ending…" : "")
                                font.pixelSize: Theme.label
                                font.weight: row.isPicked ? Font.DemiBold : Font.Normal
                                Layout.fillWidth: true
                            }
                            C.Label {
                                text: page.grouped ? "×" + row.entry.count : row.entry.pid
                                color: Theme.textDim
                                font.pixelSize: Theme.small
                                font.family: page.grouped ? Theme.font : Theme.mono
                                font.features: ({"tnum": 1})
                                horizontalAlignment: Text.AlignRight
                                Layout.preferredWidth: 64
                            }
                            C.Label {
                                text: row.entry.user || "several"
                                color: Theme.textDim
                                font.pixelSize: Theme.small
                                Layout.preferredWidth: 72
                            }
                            // CPU with a slim bar under it, against the busiest row in the list.
                            Item {
                                Layout.preferredWidth: 86
                                Layout.fillHeight: true
                                Rectangle {
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 5
                                    height: 2
                                    radius: 1
                                    width: parent.width * Math.min(1, row.entry.cpu / table.cpuTop)
                                    color: Theme.accentLine
                                    Behavior on width { NumberAnimation { duration: Theme.reduced ? 0 : Theme.fast } }
                                }
                                C.Label {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: row.entry.cpu.toFixed(1) + "%"
                                    color: row.entry.cpu >= 1 ? Theme.text : Theme.textSecondary
                                    font.pixelSize: Theme.label
                                    font.features: ({"tnum": 1})
                                }
                            }
                            C.Label {
                                text: page.system.bytes(row.entry.memory)
                                color: Theme.textSecondary
                                font.pixelSize: Theme.label
                                font.features: ({"tnum": 1})
                                horizontalAlignment: Text.AlignRight
                                Layout.preferredWidth: 86
                            }
                            C.Label {
                                text: row.entry.disk === null ? "–" : row.entry.disk === 0 ? "0" : page.system.rate(row.entry.disk)
                                color: row.entry.disk ? Theme.textSecondary : Theme.textFaint
                                font.pixelSize: Theme.label
                                font.features: ({"tnum": 1})
                                horizontalAlignment: Text.AlignRight
                                Layout.preferredWidth: 92
                            }
                        }
                    }
                }
                C.EmptyState {
                    visible: tableModel.count === 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    glyph: page.query !== "" ? "search" : "gauge"
                    title: page.query !== "" ? "No process matches “" + page.query.trim() + "”" : "Reading processes…"
                    description: page.query !== "" ? "Search looks at names, PIDs and users." : ""
                }
            }
        }

        // The picked process (or app): what it is and runs, and the ways to end it.
        C.Card {
            visible: !!page.picked
            Layout.fillWidth: true
            Layout.preferredHeight: detailColumn.implicitHeight + 24
            ColumnLayout {
                id: detailColumn
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 12
                anchors.topMargin: 12
                anchors.bottomMargin: 12
                spacing: 6
                readonly property var entry: page.picked || page.blank
                readonly property var info: page.details
                readonly property bool single: entry.count === 1
                readonly property string key: entry.key
                readonly property var first: entry.members.length ? entry.members[0] : page.system.ghost
                readonly property bool lingers: single && page.system.lingering(page.system.processKey(first), page.system.revision)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    C.Label {
                        text: detailColumn.entry.name
                        font.pixelSize: Theme.lead
                        font.weight: 650
                        elide: Text.ElideRight
                        Layout.maximumWidth: 320
                    }
                    C.Label {
                        text: detailColumn.single ? page.stateWord(detailColumn.info ? detailColumn.info.state : detailColumn.entry.state)
                                                  : detailColumn.entry.count + " processes"
                        color: Theme.textDim
                        font.pixelSize: Theme.small
                        elide: Text.ElideNone
                    }
                    C.Label {
                        visible: detailColumn.lingers
                        text: "Still running"
                        color: Theme.warning
                        font.pixelSize: Theme.small
                        elide: Text.ElideNone
                    }
                    Item { Layout.fillWidth: true }
                    C.Label {
                        visible: !detailColumn.entry.endable
                        text: detailColumn.entry.own ? "Part of your session; can't be ended here" : "Belongs to another user"
                        color: Theme.textFaint
                        font.pixelSize: Theme.small
                        elide: Text.ElideNone
                    }
                    C.Button {
                        visible: detailColumn.single && !!detailColumn.info && detailColumn.info.command !== ""
                        text: "Copy command"
                        flat: true
                        labelSize: Theme.small
                        implicitHeight: 30
                        onClicked: ShellState.run("clipboard.write", {text: detailColumn.info.command}, () => ShellState.message("Command copied", "success"))
                    }
                    C.Button {
                        id: endKey
                        readonly property string arm: detailColumn.single ? detailColumn.key : detailColumn.entry.key
                        readonly property bool sure: page.system.armed === arm
                        visible: detailColumn.entry.endable
                        text: sure ? "Sure?" : detailColumn.single ? "End" : "End all " + detailColumn.entry.members.filter(member => member.own && !member.protected).length
                        hint: detailColumn.single ? "Ask it to quit · Delete" : "Ask each of them to quit · Delete"
                        implicitHeight: 30
                        labelSize: Theme.small
                        foreground: sure ? Theme.dangerText : Theme.text
                        onClicked: page.endPicked(false)
                    }
                    // Force quit stops it at once, unsaved work and all; offered first once End hasn't worked.
                    C.Button {
                        readonly property bool sure: page.system.armed === "force:" + detailColumn.key
                        visible: detailColumn.single && detailColumn.entry.endable
                        text: sure ? "Sure? Unsaved work is lost" : "Force quit"
                        hint: "Stop it at once · Shift+Delete"
                        danger: true
                        implicitHeight: 30
                        labelSize: Theme.small
                        onClicked: page.endPicked(true)
                    }
                }
                // The whole command line, or for an app the processes it runs as.
                C.Label {
                    text: detailColumn.single ? (detailColumn.info ? detailColumn.info.command : "…")
                                              : "PIDs " + detailColumn.entry.members.map(member => member.pid).sort((a, b) => a - b).slice(0, 24).join(", ")
                                                + (detailColumn.entry.count > 24 ? " and " + (detailColumn.entry.count - 24) + " more" : "")
                    color: Theme.textSecondary
                    font.family: detailColumn.single ? Theme.mono : Theme.font
                    font.pixelSize: Theme.small
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
                C.Label {
                    readonly property var info: detailColumn.info
                    readonly property var entry: detailColumn.entry
                    text: {
                        if (!detailColumn.single)
                            return "Together " + entry.cpu.toFixed(1) + "% CPU · " + page.system.bytes(entry.memory)
                                + (entry.disk ? " · disk " + page.system.rate(entry.disk) : "");
                        if (!info)
                            return "PID " + entry.pid;
                        return ["PID " + info.pid,
                                info.parent ? "started by " + info.parent + " (" + info.ppid + ")" : "",
                                info.user,
                                info.threads + (info.threads === 1 ? " thread" : " threads"),
                                "running " + Format.span(info.age),
                                info.nice !== 0 ? "nice " + info.nice : "",
                                info.swap > 0 ? page.system.bytes(info.swap) + " in swap" : ""].filter(part => part !== "").join(" · ");
                    }
                    color: Theme.textDim
                    font.pixelSize: Theme.small
                    Layout.fillWidth: true
                }
            }
        }

        // What the keys do here.
        RowLayout {
            Layout.fillWidth: true
            spacing: 14
            Repeater {
                model: [{key: "↑↓", text: "Pick"}, {key: "Del", text: "End"}, {key: "Shift Del", text: "Force quit"}, {key: "/", text: "Find"}, {key: "Ctrl Tab", text: "Usage"}]
                RowLayout {
                    required property var modelData
                    spacing: 6
                    C.KeyHint { text: parent.modelData.key }
                    C.Label { text: parent.modelData.text; color: Theme.textDim; font.pixelSize: Theme.small; elide: Text.ElideNone }
                }
            }
            Item { Layout.fillWidth: true }
            C.Label {
                text: "CPU is a share of the whole processor; Disk shows your own processes"
                color: Theme.textFaint
                font.pixelSize: Theme.caption
                elide: Text.ElideNone
            }
        }
    }
}
