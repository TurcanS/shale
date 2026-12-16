"""Scenes: a saved way of working, the apps on each Page and the computer's settings, switched to in one go.

The shell keeps the Scenes (the `scenes` setting) and applies their settings; this module reads the windows a Scene
saves, checks saved Scenes, and works out what a switch does to each window. Hidden windows wait on a special
workspace of their own Scene, `special:shale-scene-<id>`; the None choice hides its windows the same way."""
import configparser
import os
from pathlib import Path
import re
import shlex

from shortcuts import lua_string

ID = re.compile(r"[a-z0-9-]{1,24}")
HIDDEN = "special:shale-scene-"
NONE = "none"
MAX_SCENES = 12
MAX_WINDOWS = 40
LEAVES = ("hide", "close")
# What a Scene sets besides its windows, and the values each part takes.
POWER_MODES = ("power-saver", "balanced", "performance", "max")
TONES = ("charcoal", "midnight", "warm")
# Desktop entry field codes, which a command run without files or URLs leaves out.
FIELD_CODE = re.compile(r"%[fFuUdDnNickvm%]")


def hidden_workspace(scene):
    return HIDDEN + (scene or NONE)


def hidden_scene(workspace_name):
    """The Scene whose hidden workspace this is ("" for None), or None for any other workspace."""
    if not isinstance(workspace_name, str) or not workspace_name.startswith(HIDDEN):
        return None
    scene = workspace_name[len(HIDDEN):]
    return "" if scene == NONE else scene


def _text(value, limit):
    return isinstance(value, str) and 0 < len(value) <= limit and "\0" not in value


def _pair(value):
    return (value is None or isinstance(value, list) and len(value) == 2
            and all(type(n) is int and -100000 <= n <= 100000 for n in value))


def check_window(window):
    if not isinstance(window, dict) or not {"class", "command", "workspace"} <= set(window) <= {
            "class", "command", "cwd", "workspace", "monitor", "floating", "at", "size"}:
        raise ValueError("Incorrect window in a Scene.")
    if not _text(window["class"], 200) or not isinstance(window["command"], list) or not 0 < len(window["command"]) <= 50 \
            or not all(_text(arg, 1000) for arg in window["command"]):
        raise ValueError("Incorrect window in a Scene.")
    if type(window["workspace"]) is not int or not 1 <= window["workspace"] <= 99:
        raise ValueError("Incorrect window in a Scene.")
    if "cwd" in window and not (window["cwd"] == "" or _text(window["cwd"], 4096) and window["cwd"].startswith("/")):
        raise ValueError("Incorrect window in a Scene.")
    if "monitor" in window and not (window["monitor"] == "" or _text(window["monitor"], 64)):
        raise ValueError("Incorrect window in a Scene.")
    if type(window.get("floating", False)) is not bool or not _pair(window.get("at")) or not _pair(window.get("size")):
        raise ValueError("Incorrect window in a Scene.")


def check_settings(value):
    if not isinstance(value, dict) or not set(value) <= {"power", "dnd", "output", "grayscale", "night", "tone", "wallpapers"}:
        raise ValueError("Incorrect settings in a Scene.")
    if "power" in value and value["power"] not in POWER_MODES:
        raise ValueError("Incorrect power mode in a Scene.")
    if "tone" in value and value["tone"] not in TONES:
        raise ValueError("Incorrect surface tone in a Scene.")
    if not all(type(value[key]) is bool for key in ("dnd", "grayscale", "night") if key in value):
        raise ValueError("Incorrect settings in a Scene.")
    if "output" in value and not (value["output"] == "" or _text(value["output"], 300)):
        raise ValueError("Incorrect sound output in a Scene.")
    walls = value.get("wallpapers", {})
    if not isinstance(walls, dict) or len(walls) > 16 or not all(_text(k, 64) and _text(v, 4096) and v.startswith("/")
                                                                  for k, v in walls.items()):
        raise ValueError("Incorrect wallpapers in a Scene.")


def check(value):
    """Raises ValueError unless `value` is a usable `scenes` setting."""
    if not isinstance(value, list) or len(value) > MAX_SCENES:
        raise ValueError(f"Keep up to {MAX_SCENES} Scenes.")
    seen_ids, seen_names = set(), set()
    for scene in value:
        if not isinstance(scene, dict) or set(scene) != {"id", "name", "leave", "used", "settings", "windows"}:
            raise ValueError("Incorrect Scene.")
        if not isinstance(scene["id"], str) or not ID.fullmatch(scene["id"]) or scene["id"] == NONE or scene["id"] in seen_ids:
            raise ValueError("Incorrect Scene.")
        name = scene["name"]
        if not _text(name, 24) or name.strip() != name or name.lower() in seen_names or name.lower() == "none":
            raise ValueError("Give each Scene its own name of up to 24 characters.")
        seen_ids.add(scene["id"])
        seen_names.add(name.lower())
        if scene["leave"] not in LEAVES:
            raise ValueError("Choose Hide or Close for leaving a Scene.")
        if type(scene["used"]) not in (int, float) or not 0 <= scene["used"] < 1e14:
            raise ValueError("Incorrect Scene.")
        check_settings(scene["settings"])
        # null: a starter Scene whose windows were never saved.
        if scene["windows"] is not None:
            if not isinstance(scene["windows"], list) or len(scene["windows"]) > MAX_WINDOWS:
                raise ValueError(f"A Scene keeps up to {MAX_WINDOWS} windows.")
            for window in scene["windows"]:
                check_window(window)
    return True


def check_current(value):
    return value == "" or isinstance(value, str) and bool(ID.fullmatch(value)) and value != NONE


# Reading windows ---------------------------------------------------------------------------------------------------

def application_dirs(environ=os.environ, home=None):
    home = Path(home or Path.home())
    data_home = Path(environ.get("XDG_DATA_HOME") or home / ".local/share")
    dirs = [data_home] + [Path(d) for d in (environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":") if d]
    return [d / "applications" for d in dirs]


def read_entry(path):
    """(Exec as a list, StartupWMClass) of a desktop file, or None when it can't be run."""
    parser = configparser.ConfigParser(interpolation=None, strict=False)
    parser.optionxform = str
    try:
        parser.read(path, encoding="utf-8")
        entry = parser["Desktop Entry"]
    except (configparser.Error, KeyError, OSError, UnicodeDecodeError):
        return None
    if entry.get("Type", "Application") != "Application" or not entry.get("Exec"):
        return None
    try:
        command = shlex.split(FIELD_CODE.sub("", entry["Exec"]))
    except ValueError:
        return None
    return (command, entry.get("StartupWMClass", "")) if command else None


def desktop_index(dirs):
    """[(file name without .desktop, lowercased; StartupWMClass, lowercased; command)] for every runnable entry, the
    first folder winning for a name that is in several (your own entries over the system's)."""
    seen, index = set(), []
    for folder in dirs:
        try:
            files = sorted(folder.rglob("*.desktop"))
        except OSError:
            continue
        for path in files:
            stem = path.stem.lower()
            if stem in seen:
                continue
            seen.add(stem)
            entry = read_entry(path)
            if entry:
                index.append((stem, entry[1].lower(), entry[0]))
    return index


def desktop_command(window_class, index):
    """The command of the desktop entry for a window class: by StartupWMClass, then by file name (`firefox.desktop`,
    `org.gnome.Nautilus.desktop`, or the last part of a reverse-DNS name). None when no entry matches."""
    wanted = window_class.lower()
    by_class = next((command for _, wm_class, command in index if wm_class == wanted), None)
    if by_class:
        return by_class
    return next((command for stem, _, command in index if stem == wanted or stem.rsplit(".", 1)[-1] == wanted), None)


def process_children(proc=Path("/proc")):
    """{pid: [child pids]} from /proc/*/stat."""
    children = {}
    try:
        entries = list(proc.iterdir())
    except OSError:
        return children
    for entry in entries:
        if not entry.name.isdigit():
            continue
        try:
            stat = (entry / "stat").read_text()
            parent = int(stat[stat.rindex(")") + 2:].split()[1])
        except (OSError, ValueError, IndexError):
            continue
        children.setdefault(parent, []).append(int(entry.name))
    return children


def working_directory(pid, children, proc=Path("/proc")):
    """Where a window's process works. A terminal's own folder is where it started; its shell's, which a child
    whose folder differs from the terminal's is (kitty's helpers stay where kitty is), is where you are."""
    def cwd(candidate):
        try:
            path = os.readlink(proc / str(candidate) / "cwd")
        except OSError:
            return ""
        return path if path.startswith("/") and not path.endswith(" (deleted)") else ""
    own = cwd(pid)
    moved = next((path for path in map(cwd, sorted(children.get(pid, []))) if path and path != own), "")
    return moved or own


# What a terminal window runs again: its shell's editor or other interactive program, never an arbitrary command
# (a script or a build that ran there must not run a second time just because a Scene opened).
SHELLS = ("bash", "zsh", "fish", "sh", "dash", "nu", "ksh", "tcsh", "xonsh", "elvish")
PROGRAMS = ("nvim", "vim", "vi", "nano", "hx", "helix", "micro", "kak", "emacs", "htop", "btop", "top", "less", "man",
            "ranger", "yazi", "lf", "nnn", "lazygit", "tig", "mc", "ncdu", "ssh", "mosh")
# After the program quits, the terminal keeps a shell, as it had before.
KEEP_SHELL = ["sh", "-c", '"$@"; exec "${SHELL:-sh}"', "sh"]


def comm(pid, proc):
    try:
        return (proc / str(pid) / "comm").read_text(errors="replace").strip()
    except OSError:
        return ""


def terminal_command(command, pid, children, proc, *, from_process):
    """Restore a simple foreground program only when a terminal has one unambiguous shell."""
    from settings_schema import TERMINALS
    name = Path(command[0]).name
    prefix = next((t for t in TERMINALS if t[0] == name), None)
    if not prefix:
        return command
    # Ignore an ad hoc terminal command line, but keep a configured desktop entry intact.
    if from_process:
        command = command[:1]
    elif len(command) != 1:
        return command
    shells = [child for child in children.get(pid, []) if comm(child, proc) in SHELLS]
    if len(shells) != 1:
        return command
    for child in children.get(shells[0], []):
        program = comm(child, proc)
        if program not in PROGRAMS:
            continue
        try:
            stat = (proc / str(child) / "stat").read_text()
            fields = stat[stat.rindex(")") + 2:].split()
            if fields[2] != fields[5]:  # process group and terminal foreground group
                continue
        except (OSError, ValueError, IndexError):
            continue
        args = process_command(child, proc)
        if not args or Path(args[0]).name != program:
            continue
        # Options can run scripts, and arguments after a remote host can be a command.
        if any(arg.startswith(("-", "+")) for arg in args[1:]) or (program in ("ssh", "mosh") and len(args) != 2):
            continue
        launch = command + list(prefix[1:]) + KEEP_SHELL + [program] + args[1:]
        if len(launch) <= 50 and all(_text(arg, 1000) for arg in launch):
            return launch
    return command


def process_command(pid, proc=Path("/proc")):
    try:
        args = (proc / str(pid) / "cmdline").read_bytes().split(b"\0")
    except OSError:
        return None
    args = [arg.decode(errors="replace") for arg in args if arg]
    # A Flatpak's process sees paths inside its sandbox; those can't be started from outside it.
    return args if args and not args[0].startswith("/app/") else None


def capture(clients, monitors, dirs, proc=Path("/proc")):
    """The windows on regular Pages as a Scene saves them, in Page order, and the classes Shale can't reopen."""
    origin = {m["id"]: m for m in monitors}
    children = process_children(proc)
    index = None
    commands, windows, missing = {}, [], []
    # A special workspace (a Scene's hidden one, the scratch page) has no id in Hyprland's answer.
    for client in sorted(clients, key=lambda c: ((c.get("workspace") or {}).get("id", 0), *c.get("at", (0, 0)))):
        workspace = client.get("workspace") or {}
        if not client.get("mapped", True) or not isinstance(workspace.get("id"), int) or not 1 <= workspace["id"] <= 99:
            continue
        window_class = client.get("class") or client.get("initialClass") or ""
        if not window_class:
            continue
        if window_class not in commands:
            index = desktop_index(dirs) if index is None else index
            commands[window_class] = desktop_command(window_class, index)
        pid = client.get("pid", 0)
        desktop = commands[window_class]
        command = desktop or process_command(pid, proc)
        if not command:
            missing.append(window_class)
            continue
        command = terminal_command(command, pid, children, proc, from_process=not desktop)
        monitor = origin.get(client.get("monitor"), {})
        window = {"class": window_class, "command": command, "workspace": workspace["id"],
                  "cwd": working_directory(pid, children, proc), "monitor": monitor.get("name", ""),
                  "floating": bool(client.get("floating"))}
        if window["floating"] and monitor:
            window["at"] = [client["at"][0] - monitor.get("x", 0), client["at"][1] - monitor.get("y", 0)]
            window["size"] = list(client["size"])
        try:
            check_window(window)
        except ValueError:
            # A command too long to keep (a game started with its whole classpath) is one Shale can't reopen.
            missing.append(window_class)
            continue
        windows.append(window)
    return windows[:MAX_WINDOWS], sorted(set(missing))


# Switching ---------------------------------------------------------------------------------------------------------

def plan(clients, leaving, leave, entering, layout, returning_only, origins):
    """What a switch does to each window, as a list of steps:
    ("show", address, page): a hidden window of the Scene entered goes back to its Page;
    ("move", address, page): a window of the Scene left that the one entered also has moves to where it keeps it;
    ("hide", address, page): any other window of the Scene left waits on its hidden workspace (page: where it was);
    ("close", address, None): or closes, when that Scene closes its windows on leaving;
    ("launch", window, None): a saved window nothing open covers.

    `leave` is "hide", "close" or "keep" (at login: windows already open are left where they are unless claimed).
    `returning_only`: the Scene entered still has its hidden windows, which are its windows now; nothing launches.
    `origins` maps a hidden window's address to the Page it was on."""
    steps = []
    needed = list(layout or [])

    def claim(window_class):
        for index, window in enumerate(needed):
            if window["class"].lower() == window_class.lower():
                return needed.pop(index)
        return None

    target = hidden_workspace(entering)
    for client in clients:
        if (client.get("workspace") or {}).get("name") == target:
            claim(client.get("class") or "")
            steps.append(("show", client["address"], origins.get(client["address"]) or 1))
    for client in clients:
        workspace = client.get("workspace") or {}
        if not isinstance(workspace.get("id"), int) or workspace["id"] < 1:
            continue
        window = claim(client.get("class") or "")
        if window:
            if window["workspace"] != workspace["id"]:
                steps.append(("move", client["address"], window["workspace"]))
        elif leave == "close":
            steps.append(("close", client["address"], None))
        elif leave == "hide":
            steps.append(("hide", client["address"], workspace["id"]))
    if not returning_only:
        steps += [("launch", window, None) for window in needed]
    return steps


def launch_command(window):
    """The shell command Hyprland runs for a saved window: in its folder, replacing the shell so the window's process
    is the one Hyprland started (its rules follow that process)."""
    command = " ".join(shlex.quote(arg) for arg in window["command"])
    cwd = window.get("cwd") or ""
    return (f"cd {shlex.quote(cwd)} 2>/dev/null; exec {command}" if cwd else f"exec {command}")


def launch_lua(window, monitors):
    """`hl.dispatch(hl.dsp.exec_cmd(...))`, in a pcall so one failing step leaves the others, with the window rules that open it on its Page without going there, and a
    floating window at its place when its screen is here."""
    rules = [f"workspace = {lua_string(str(window['workspace']) + ' silent')}"]
    if window.get("floating"):
        rules.append("float = true")
        here = any(m.get("name") == window.get("monitor") for m in monitors)
        if here and window.get("at"):
            rules.append(f"move = {{ {window['at'][0]}, {window['at'][1]} }}")
        if window.get("size"):
            rules.append(f"size = {{ {window['size'][0]}, {window['size'][1]} }}")
    return f"pcall(hl.dispatch, hl.dsp.exec_cmd({lua_string(launch_command(window))}, {{ {', '.join(rules)} }}))"


def window_lua(step, hidden):
    """Lua for a show, move, hide or close step (in a pcall: the window may have gone since); `hidden` is the workspace the Scene being left hides its windows on."""
    kind, address, page = step
    window = lua_string("address:" + address)
    if kind == "close":
        return f"pcall(hl.dispatch, hl.dsp.window.close({{ window = {window} }}))"
    workspace = lua_string(hidden) if kind == "hide" else str(int(page))
    return f"pcall(hl.dispatch, hl.dsp.window.move({{ window = {window}, workspace = {workspace}, follow = false }}))"
