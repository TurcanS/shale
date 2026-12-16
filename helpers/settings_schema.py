"""The settings schema: what each setting defaults to, which values it takes, the message for one it can't, which
Settings page resets it and whether it stays on this computer. core/settings.json holds the table, which the shell
reads too; this module adds the named checks for values a list of choices can't describe."""
import json
import math
import os
from pathlib import Path
import re

import bluetooth_keep
import equalizer
import power
import scenes
import shortcuts
import wallpaper
import weather

TABLE_FILE = Path(__file__).resolve().parents[1] / "core/settings.json"
TABLE = {key: entry for key, entry in json.loads(TABLE_FILE.read_text()).items() if key != "//"}

# Bar items and Control parts, as core/barItems.js and core/controlItems.js name them. A layout lists only what the
# user arranged; the shell puts anything it doesn't mention in its default place.
BAR_ITEMS = ("workspaces", "windowTitle", "clock", "media", "tray", "recording", "privacy", "focus", "timer",
             "stayAwake", "airdrop", "keyboard", "vpn", "wifi", "audio", "battery", "notifications", "control",
             # No longer on the bar, but layouts saved before may still list them; the shell skips them.
             "launcher", "wallpapers", "lock")
# Never hidden: what is recording or listening stays visible, and Control leads back to Settings.
BAR_REQUIRED = ("recording", "privacy", "control")
CONTROL_TILES = ("wifi", "bluetooth", "airdrop", "dnd", "awake", "grayscale", "night", "lid")
CONTROL_SECTIONS = ("scenes", "focus", "levels", "media")
CONTROL_FOOTER = ("capture", "settings", "lock", "session")
# Desktop widget cards, as core/parts.js names them.
WIDGET_CARDS = ("clock", "sky", "note", "system", "player", "timers")
MAX_WIDGET_CARDS = 6
# How each terminal takes a command to run; $TERMINAL is assumed to follow the common -e convention.
TERMINALS = (("xdg-terminal-exec",), ("foot",), ("kitty",), ("alacritty", "-e"), ("wezterm", "start", "--"),
             ("ghostty", "-e"), ("konsole", "-e"), ("gnome-terminal", "--"))


def user_dir(name, fallback, home=None):
    """An XDG user directory such as PICTURES from user-dirs.dirs (localized, e.g. ~/Bilder), as ~/path."""
    home = home or Path.home()
    config = Path(os.environ.get("XDG_CONFIG_HOME") or home / ".config") / "user-dirs.dirs"
    try:
        lines = config.read_text().splitlines()
    except OSError:
        return fallback
    for line in lines:
        match = re.fullmatch(rf'XDG_{name}_DIR="(.*)"', line.strip())
        if not match:
            continue
        path = Path(match[1].replace("$HOME", str(home)))
        if not path.is_absolute() or path == home:
            return fallback  # xdg-user-dirs points a disabled directory at $HOME itself
        return "~/" + str(path.relative_to(home)) if path.is_relative_to(home) else str(path)
    return fallback


def defaults(home=None):
    """Every setting's default. A folder starts in its XDG user directory: ~/Pictures/Screenshots becomes
    ~/Bilder/Screenshots where Pictures is localized."""
    values = {}
    for key, entry in TABLE.items():
        value = entry["default"]
        if "xdg" in entry:
            base = "/".join(value.split("/")[:2])
            value = user_dir(entry["xdg"], base, home) + value[len(base):]
        values[key] = value
    return values


DEFAULTS = defaults()
# Personal history and state, and this computer's folders and screens; a settings export leaves them out and an
# import ignores them, so a file from elsewhere can't redirect where screenshots, recordings or downloads are saved,
# hide a bar here, or turn activity recording on without the question the Activity panel asks.
PRIVATE_KEYS = tuple(key for key, entry in TABLE.items() if entry.get("private"))
# What a restore of the settings from before leaves as it is now: shortcuts are bound in the compositor, and a
# session or timer from then would be stale.
RESTORE_KEEPS = tuple(key for key, entry in TABLE.items() if entry.get("restoreKeeps"))


def pages():
    """The settings each Settings page owns, for its reset key: {page: [key, ...]}."""
    owned = {}
    for key, entry in TABLE.items():
        if "page" in entry:
            owned.setdefault(entry["page"], []).append(key)
    return owned


def accent_luminance(value):
    if type(value) is not str or not re.fullmatch(r"#[0-9a-fA-F]{6}", value):
        return None
    channels = [int(value[index:index + 2], 16) / 255 for index in (1, 3, 5)]
    linear = [channel / 12.92 if channel <= 0.04045 else ((channel + 0.055) / 1.055) ** 2.4 for channel in channels]
    return sum(weight * channel for weight, channel in zip((0.2126, 0.7152, 0.0722), linear))


def is_time(value):
    """A positive epoch time in milliseconds, as JavaScript's Date.now() gives it."""
    return type(value) in (int, float) and math.isfinite(value) and 0 < value < 1e14


def names(value, count, length):
    """A list of up to `count` different, non-empty strings of up to `length` characters."""
    return (len(value) <= count and all(isinstance(item, str) and 0 < len(item) <= length for item in value)
            and len(set(value)) == len(value))


def counts(value, count, length):
    """How often something was used: up to `count` names, each with a whole number up to 1000 (the shell's cap)."""
    return len(value) <= count and all(isinstance(name, str) and 0 < len(name) <= length and type(uses) is int
                                       and 0 <= uses <= 1000 for name, uses in value.items())


def ids(lists, known, what):
    """Lists of IDs from `known`, none repeated across them."""
    if not all(isinstance(items, list) for items in lists):
        raise ValueError(f"Incorrect {what}.")
    found = [item for items in lists for item in items]
    if not all(isinstance(item, str) and item in known for item in found) or len(found) != len(set(found)):
        raise ValueError(f"Incorrect {what}.")
    return True


def focus_session(value):
    # "recorded": where Activity's record already ends, for a session resumed with Undo. "paused": when a paused
    # session stopped counting down; "pausedFor": how long it was paused before, which its ring leaves out.
    return not value or ({"started", "ends"} <= set(value) <= {"started", "ends", "recorded", "paused", "pausedFor"}
                         and all(is_time(value[k]) for k in value) and value["started"] < value["ends"]
                         and value["started"] <= value.get("recorded", value["started"]) <= value["ends"]
                         and value["started"] <= value.get("paused", value["started"]) <= value["ends"]
                         and value.get("pausedFor", 0) < value["ends"] - value["started"])


def bar_layout(value):
    if not set(value) <= {"left", "center", "right", "hidden"}:
        return False
    ids(list(value.values()), BAR_ITEMS, "bar layout")
    if set(value.get("hidden", [])) & set(BAR_REQUIRED):
        raise ValueError("The recording, privacy and Control items can't be hidden.")
    return True


def control_layout(value):
    if not set(value) <= {"tiles", "hiddenTiles", "sections", "footer", "hiddenFooter"}:
        return False
    ids([value.get("tiles", []), value.get("hiddenTiles", [])], CONTROL_TILES, "Control tiles")
    ids([value.get("footer", []), value.get("hiddenFooter", [])], CONTROL_FOOTER, "Control buttons")
    sections = value.get("sections", {})
    if not isinstance(sections, dict) or not set(sections) <= set(CONTROL_SECTIONS) or not all(type(v) is bool for v in sections.values()):
        raise ValueError("Incorrect Control sections.")
    if "settings" in value.get("hiddenFooter", []):
        raise ValueError("The Settings button can't be hidden.")
    return True


def validated(check):
    """A check that raises its own message (another module's validator) and otherwise passes."""
    def run(value):
        check(value)
        return True
    return run


# The named checks core/settings.json refers to: True for a usable value, False for the entry's message, or a
# ValueError with a more precise one.
CHECKS = {
    "accent": lambda value: (luminance := accent_luminance(value)) is not None and luminance >= 0.28,
    "folder": lambda value: (value.startswith("~/") or value.startswith("/")) and not re.search(r"[\0\r\n]", value) and len(value) <= 4096,
    "wallpaperFit": lambda value: value in wallpaper.FITS,
    # [from, to] in whole hours; [] when off. 22 to 7 runs over midnight.
    "quietHours": lambda value: not value or (len(value) == 2 and all(type(hour) is int and 0 <= hour <= 23 for hour in value)
                                              and value[0] != value[1]),
    "outputs": lambda value: names(value, 16, 64),
    "pinnedApps": lambda value: names(value, 200, 300),
    # The shell keeps the 200 most used apps and the 60 most used emoji.
    "appUsage": lambda value: counts(value, 250, 300),
    "emojiUsage": lambda value: counts(value, 100, 64),
    "eqPreset": lambda value: value in (*equalizer.PRESETS, "custom"),
    "bluetoothAddresses": lambda value: len(value) <= 32 and all(isinstance(a, str) and bluetooth_keep.ADDRESS.match(a) for a in value)
                                        and len(set(value)) == len(value),
    "weatherUnits": lambda value: value in weather.UNITS,
    "focusSession": focus_session,
    "timers": lambda value: len(value) <= 10 and all(isinstance(t, dict) and set(t) == {"label", "ends", "seconds"}
                                                     and isinstance(t["label"], str) and len(t["label"]) <= 60
                                                     and is_time(t["ends"]) and type(t["seconds"]) is int and 0 < t["seconds"] <= 86400
                                                     for t in value),
    "runHistory": lambda value: len(value) <= 20 and all(isinstance(c, str) and 0 < len(c) <= 500 for c in value),
    "barLayout": bar_layout,
    "controlLayout": control_layout,
    "widgetCards": lambda value: len(value) <= MAX_WIDGET_CARDS and all(isinstance(card, str) and card in WIDGET_CARDS for card in value)
                                 and len(set(value)) == len(value),
    # "" and 0: Shale leaves the firmware's choice alone.
    "chargeMode": lambda value: value == "" or value in power.CHARGE_MODES,
    "chargeLimit": lambda value: value == 0 or value in power.CHARGE_LIMITS,
    "terminal": lambda value: value == "auto" or value in (prefix[0] for prefix in TERMINALS),
    "weatherLocation": validated(weather.validate_location),
    "eqBands": validated(equalizer.validate),
    "shortcuts": validated(shortcuts.check),
    "scenes": validated(scenes.check),
    "scene": scenes.check_current,
}


def check(key, value):
    """Raises ValueError with the message for a value of `key` the shell can't use."""
    entry = TABLE[key]
    if type(value) is not type(entry["default"]):
        raise ValueError(f"Incorrect type for {key}.")
    if "choices" in entry and value not in entry["choices"]:
        raise ValueError(entry["message"])
    try:
        usable = "check" not in entry or CHECKS[entry["check"]](value)
    except (TypeError, AttributeError, KeyError):
        # A value of the right type with the wrong things inside (a list in a list, an object without its fields): a
        # hand-edited or imported file costs only this setting.
        usable = False
    if not usable:
        raise ValueError(entry.get("message", f"Incorrect {key}."))
