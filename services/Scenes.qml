pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../core"

// Scenes: a saved way of working, the apps on each Page and the computer's settings (power mode, Do not disturb,
// sound output, the look), switched to in one go. The `scenes` setting holds them and `scene` the current one ("" is
// None). The helper (helpers/scenes.py) reads and moves the windows: the Scene left hides its windows on a special
// workspace of its own or closes them, as it says; windows the Scene entered also has move to where it keeps them.
QtObject {
    id: root
    readonly property bool loaded: Object.keys(ShellState.settings).length > 0
    readonly property var list: loaded ? ShellState.setting("scenes") : []
    readonly property string current: loaded ? ShellState.setting("scene") : ""
    readonly property var currentScene: find(current)
    property bool busy: false
    readonly property int maxScenes: 12
    // None and the three Scenes used last, for Control's strip; the rest wait behind "…".
    readonly property var recent: list.slice().sort((a, b) => b.used - a.used).slice(0, 3)

    function find(id) {
        return list.find(scene => scene.id === id) || null;
    }
    function nameOf(id) {
        const scene = find(id);
        return scene ? scene.name : "None";
    }
    // The Scene whose hidden windows wait on this workspace ("" for None), or null for any other workspace.
    function sceneOfWorkspace(name) {
        const prefix = "special:shale-scene-";
        if (typeof name !== "string" || !name.startsWith(prefix))
            return null;
        const id = name.slice(prefix.length);
        return id === "none" ? "" : id;
    }
    function isHidden(workspace) {
        return !!workspace && sceneOfWorkspace(workspace.name) !== null;
    }

    // The settings a Scene saves, as they are now.
    function settingsNow() {
        const result = {
            dnd: ShellState.setting("dnd"),
            grayscale: ShellState.grayscale,
            night: ShellState.nightLight,
            tone: ShellState.setting("surfaceTone")
        };
        const profiles = PowerModes.profiles;
        if (profiles.active)
            result.power = profiles.max === true && profiles.active === "performance" ? "max" : profiles.active;
        if (Services.output && Services.output.name)
            result.output = Services.output.name;
        const walls = {};
        for (const monitor in Wallpapers.active)
            if (Wallpapers.active[monitor])
                walls[monitor] = Wallpapers.active[monitor];
        result.wallpapers = walls;
        return result;
    }
    // What differs from the current Scene's settings: Control marks it changed, and tapping it again puts them back.
    readonly property bool changed: {
        const scene = currentScene;
        if (!scene || busy)
            return false;
        const now = settingsNow();
        const saved = scene.settings;
        for (const key of ["power", "dnd", "output", "grayscale", "night", "tone"])
            if (key in saved && key in now && saved[key] !== now[key])
                return true;
        for (const monitor in (saved.wallpapers || {}))
            if (monitor in now.wallpapers && saved.wallpapers[monitor] !== now.wallpapers[monitor])
                return true;
        return false;
    }
    // A Scene's short description: its windows and what it sets.
    function summary(scene) {
        if (!scene)
            return "plain desktop";
        const parts = [];
        if (scene.windows === null)
            parts.push("windows not saved yet");
        else
            parts.push(scene.windows.length === 1 ? "1 window" : scene.windows.length + " windows");
        const s = scene.settings;
        if (s.power)
            parts.push(s.power === "max" ? "max performance" : s.power === "power-saver" ? "saver" : s.power);
        if (s.dnd)
            parts.push("quiet on");
        if (s.night)
            parts.push("night light");
        return parts.join(" · ");
    }

    function applySettings(settings) {
        if (!settings)
            return;
        if ("dnd" in settings && settings.dnd !== ShellState.setting("dnd"))
            ShellState.setSetting("dnd", settings.dnd);
        if ("tone" in settings && settings.tone !== ShellState.setting("surfaceTone"))
            ShellState.setSetting("surfaceTone", settings.tone);
        if (settings.power) {
            const now = settingsNow().power;
            const max = settings.power === "max" && PowerModes.profiles.maxAvailable === true && !Services.onBattery;
            const wanted = settings.power === "max" && !max ? "performance" : settings.power;
            if (wanted !== now && (wanted === "max" || (PowerModes.profiles.profiles || []).indexOf(wanted) >= 0))
                Backend.request(wanted === "max" ? "power.max" : "power.set", {profile: wanted}, (r, e) => {
                    if (e)
                        ShellState.message(e.message, "error");
                    else
                        PowerModes.profiles = r;
                });
        }
        if (settings.output) {
            const node = Services.audioOutputs.find(n => n.name === settings.output);
            if (node && node !== Services.output)
                Services.setOutput(node);
        }
        if (("grayscale" in settings && settings.grayscale !== ShellState.grayscale) || ("night" in settings && settings.night !== ShellState.nightLight))
            ShellState.setScreenTint("grayscale" in settings ? settings.grayscale : ShellState.grayscale, "night" in settings ? settings.night : ShellState.nightLight);
        const screens = Quickshell.screens.map(s => s.name);
        wallpaperQueue = Object.keys(settings.wallpapers || {}).filter(m => screens.indexOf(m) >= 0 && Wallpapers.active[m] !== settings.wallpapers[m])
            .map(m => ({monitor: m, path: settings.wallpapers[m]}));
        nextWallpaper();
    }
    // Wallpapers change one screen at a time, each with its crossfade.
    property var wallpaperQueue: []
    function nextWallpaper() {
        if (!wallpaperQueue.length || Wallpapers.busy || Wallpapers.downloading)
            return;
        const next = wallpaperQueue[0];
        wallpaperQueue = wallpaperQueue.slice(1);
        Wallpapers.apply({path: next.path}, Wallpapers.active[next.monitor] || "", next.monitor);
    }
    property Connections wallpapers: Connections {
        target: Wallpapers
        function onFinished(success) {
            root.nextWallpaper();
        }
    }

    // Switches to a Scene ("" for None). opts: {focus: a window address to show, windows and settings: what Undo puts
    // back, undo: true when it does, restore: at login, when the windows already open stay where they are}.
    function switchTo(id, opts) {
        opts = opts || {};
        if (busy)
            return;
        const target = id ? find(id) : null;
        if (id && !target) {
            ShellState.message("There is no Scene called " + id, "error");
            return;
        }
        // The current one again: its settings come back, and the windows stay as they are.
        if (id === current && !opts.restore && !opts.undo && !opts.focus) {
            applySettings(target ? target.settings : null);
            return;
        }
        const leaving = currentScene;
        const previous = current;
        const before = settingsNow();
        const windows = opts.windows !== undefined ? opts.windows : target && target.windows ? target.windows : [];
        busy = true;
        Backend.request("scene.switch", {
            from: opts.restore ? "" : current,
            to: id,
            leave: opts.restore ? "keep" : leaving ? leaving.leave : "hide",
            windows: windows,
            focus: opts.focus || ""
        }, (r, e) => {
            busy = false;
            if (e) {
                ShellState.message(e.message, "error");
                return;
            }
            ShellState.setSetting("scene", id);
            if (target)
                ShellState.setSetting("scenes", list.map(scene => scene.id === id ? Object.assign({}, scene, {used: Date.now()}) : scene));
            if (opts.restore)
                restoreSettings.restart();
            else
                applySettings(opts.undo ? opts.settings : target ? target.settings : null);
            if (r.stillOpen.length) {
                ShellState.message(r.stillOpen.join(", ") + (r.stillOpen.length === 1 ? " is" : " are") + " still open: it may have unsaved work", "info");
                return;
            }
            if (opts.restore || opts.undo)
                return;
            ShellState.message("Switched to " + (target ? target.name : "None"), "info", {
                label: "Undo",
                run: () => root.switchTo(previous, {windows: r.snapshot, settings: before, undo: true})
            });
        });
    }
    // By its place in Settings → Scenes (1–9), its name or id, or "none".
    function switchByName(name) {
        const text = String(name || "").trim().toLowerCase();
        if (text === "none" || text === "0")
            return switchTo("");
        const scene = /^[1-9]$/.test(text) ? list[Number(text) - 1] : list.find(s => s.id === text || s.name.toLowerCase() === text);
        if (scene)
            switchTo(scene.id);
        else
            ShellState.message("There is no Scene " + name, "error");
    }

    // Names: up to 24 characters, each Scene its own, and never None.
    function nameProblem(name, exceptId) {
        const text = String(name || "").trim();
        if (!text || text.length > 24)
            return "Use 1 to 24 characters";
        if (text.toLowerCase() === "none")
            return "None is the plain desktop";
        if (list.some(scene => scene.id !== exceptId && scene.name.toLowerCase() === text.toLowerCase()))
            return "Another Scene has this name";
        return "";
    }
    function newId(name) {
        const base = String(name).toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "").slice(0, 20) || "scene";
        let id = base === "none" ? "scene" : base;
        for (let n = 2; list.some(scene => scene.id === id); n++)
            id = base + "-" + n;
        return id;
    }
    // Saves what is on screen, windows and settings, as a new Scene; it becomes the current one.
    function save(name, done) {
        const text = String(name || "").trim();
        if (nameProblem(text, "") || list.length >= maxScenes || busy)
            return;
        busy = true;
        Backend.request("scene.capture", {}, (r, e) => {
            busy = false;
            if (e) {
                ShellState.message(e.message, "error");
                return;
            }
            const scene = {id: newId(text), name: text, leave: "hide", used: Date.now(), settings: settingsNow(), windows: r.windows};
            ShellState.setSetting("scenes", list.concat([scene]));
            ShellState.setSetting("scene", scene.id);
            savedMessage(scene, r.missing);
            if (done)
                done(scene);
        });
    }
    // Saves what is on screen into a Scene that exists (Update Work, or a starter's first windows).
    function update(id) {
        if (busy || !find(id))
            return;
        busy = true;
        Backend.request("scene.capture", {}, (r, e) => {
            busy = false;
            if (e) {
                ShellState.message(e.message, "error");
                return;
            }
            const scene = Object.assign({}, find(id), {settings: settingsNow(), windows: r.windows, used: Date.now()});
            ShellState.setSetting("scenes", list.map(s => s.id === id ? scene : s));
            if (current !== id)
                ShellState.setSetting("scene", id);
            savedMessage(scene, r.missing);
        });
    }
    function savedMessage(scene, missing) {
        const count = scene.windows.length === 1 ? "1 window" : scene.windows.length + " windows";
        ShellState.message("Saved " + scene.name + " · " + count + (missing.length ? " · can't reopen " + missing.join(", ") : ""), "success");
    }
    function rename(id, name) {
        const text = String(name || "").trim();
        if (nameProblem(text, id))
            return false;
        ShellState.setSetting("scenes", list.map(s => s.id === id ? Object.assign({}, s, {name: text}) : s));
        return true;
    }
    function setLeave(id, leave) {
        ShellState.setSetting("scenes", list.map(s => s.id === id ? Object.assign({}, s, {leave: leave}) : s));
    }
    function move(id, step) {
        const index = list.findIndex(s => s.id === id);
        const to = index + step;
        if (index < 0 || to < 0 || to >= list.length)
            return;
        const order = list.slice();
        order.splice(to, 0, order.splice(index, 1)[0]);
        ShellState.setSetting("scenes", order);
    }
    // Removing a Scene brings back any windows it hid, onto the Pages they came from.
    function remove(id) {
        Backend.request("scene.release", {scene: id}, (r, e) => {
            if (e)
                ShellState.message(e.message, "error");
        });
        if (current === id)
            ShellState.setSetting("scene", "");
        ShellState.setSetting("scenes", list.filter(s => s.id !== id));
    }

    // At login the current Scene opens again: its apps where they were and its settings. A shell restart within the
    // same session leaves everything as it is.
    property bool sessionChecked: false
    readonly property bool canCheck: Backend.ready && loaded
    onCanCheckChanged: checkSession()
    function checkSession() {
        if (!canCheck || sessionChecked)
            return;
        sessionChecked = true;
        // What the screen tint is now, so a Scene saved before Control opens keeps it right.
        ShellState.refreshScreenTint();
        Backend.request("scene.session", {}, (r, e) => {
            if (e || !r.fresh || !current)
                return;
            const scene = currentScene;
            if (!scene)
                ShellState.setSetting("scene", "");
            else if (scene.windows === null)
                restoreSettings.restart();
            else
                root.switchTo(scene.id, {restore: true});
        });
    }
    // Power modes and outputs arrive a moment after the helper; settings wait for them.
    property Timer restoreSettings: Timer {
        interval: 1500
        onTriggered: root.applySettings(root.currentScene ? root.currentScene.settings : null)
    }

    property IpcHandler ipc: IpcHandler {
        target: "scene"
        // A Scene by its place (1–9), name or id; "none" for None.
        function switchTo(name: string): void {
            root.switchByName(name);
        }
        function status(): string {
            return JSON.stringify({current: root.current, name: root.nameOf(root.current), changed: root.changed,
                                   scenes: root.list.map(s => ({id: s.id, name: s.name}))});
        }
    }
    Component.onCompleted: checkSession()
}
