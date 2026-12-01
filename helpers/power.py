"""Power: the laptop battery and charger, how the battery charges, and the power modes (power-profiles-daemon or
tuned-ppd over D-Bus, plus Lenovo's Max performance). Everything it reads under /sys goes through a `sys` root, so a
test can hand it a fake tree; the D-Bus properties and the root units come in as arguments too."""
import asyncio
from pathlib import Path

from errors import RequestError
import root_units

SYS = Path("/sys")
ETC = Path("/etc")
# The kernel's charge types Shale offers (Custom and Bypass belong to other tools); the levels charging can stop at.
CHARGE_MODES = ("Standard", "Long_Life", "Fast", "Adaptive", "Trickle")
CHARGE_LIMITS = (60, 70, 80, 90, 100)
# shale-charge@<choice>.service (scripts/install-battery.py) sets a charge type or level; shale-power-max.service
# (scripts/install-power-max.py) raises Lenovo's firmware limits to the highest the firmware allows.
CHARGE_UNIT = "shale-charge@.service"
MAX_UNIT = "shale-power-max.service"
PROFILES = "net.hadess.PowerProfiles"


# A request that can't be met: code "invalid", "unavailable" or "failed", and why in plain words.
PowerError = RequestError


def read(path):
    try:
        return path.read_text().strip()
    except OSError:
        return None


def batteries(sys=SYS):
    """The laptop's own batteries; a mouse's or a headset's (scope Device) and a UPS don't count."""
    return [supply for supply in sorted((sys / "class/power_supply").glob("*"))
            if read(supply / "type") == "Battery" and read(supply / "scope") != "Device"]


def charger_in(sys=SYS):
    """A mains adapter (AC*, ADP*) is online, as integration/power-max/shale-power-max checks it too."""
    return any(read(online) == "1" for online in (sys / "class/power_supply").glob("A*/online"))


def firmware_custom(sys=SYS):
    """The firmware runs its custom profile: Max performance is on."""
    return read(sys / "firmware/acpi/platform_profile") == "custom"


def charge_state(sys=SYS):
    """How the laptop battery charges: {battery, modes (the charge types it offers, in CHARGE_MODES order), mode,
    limit (the level charging stops at, or None)}. {"battery": False} on a desktop."""
    found = batteries(sys)
    if not found:
        return {"battery": False}
    modes, mode, limit = [], "", None
    for battery in found:
        words = (read(battery / "charge_types") or "").split()
        if words:
            listed = {word.strip("[]") for word in words}
            modes = [choice for choice in CHARGE_MODES if choice in listed]
            mode = next((word.strip("[]") for word in words if word.startswith("[")), "")
            break
    else:
        # Kernels before charge_types: Lenovo IdeaPad and LOQ have conservation mode on the platform device only.
        for conserve in (sys / "bus/platform/drivers/ideapad_acpi").glob("*/conservation_mode"):
            value = read(conserve)
            if value is not None:
                mode, modes = "Long_Life" if value == "1" else "Standard", ["Standard", "Long_Life"]
                break
    for battery in found:
        try:
            limit = int(read(battery / "charge_control_end_threshold"))
            break
        except (TypeError, ValueError):
            pass
    return {"battery": True, "modes": modes if len(modes) > 1 else [], "mode": mode, "limit": limit}


def has_charge_controls(sys=SYS):
    """A laptop battery here has something the root helper can set: charge types, a stop level, or Lenovo's older
    conservation mode. Broader than charge_state, which offers only the types Shale names."""
    return any((battery / "charge_types").exists() or (battery / "charge_control_end_threshold").exists()
               for battery in batteries(sys)) or any((sys / "bus/platform/drivers/ideapad_acpi").glob("*/conservation_mode"))


def charge_controls(sys=SYS, units=root_units.UNITS):
    """charge_state(), with whether the root helper that changes it is installed and the installer that adds it."""
    state = charge_state(sys)
    if state["battery"]:
        state.update(ready=root_units.installed(CHARGE_UNIT, units), installer=root_units.installer("install-battery.py"))
    return state


async def set_charge(choice, ask=True, start=root_units.start):
    """Runs shale-charge@<choice>.service: a charge type from CHARGE_MODES or a level from CHARGE_LIMITS."""
    try:
        await start(f"shale-charge@{choice}.service", ask)
    except root_units.Missing:
        raise PowerError("unavailable", "Install battery charging controls first: " + root_units.install_hint("install-battery.py")) from None
    except root_units.Failed:
        raise PowerError("failed", "The battery didn't take the change. See why: journalctl -u 'shale-charge@*'") from None


async def change_charge(change, sys=SYS, start=root_units.start):
    """One change, {mode} or {limit}, checked against what this battery offers. Returns the setting to save so the
    choice comes back at start (see keep_charge)."""
    # Off the event loop: some firmware answers battery reads slowly.
    state = await asyncio.to_thread(charge_state, sys)
    mode, limit = change.get("mode"), change.get("limit")
    if mode is not None:
        if mode not in state.get("modes", []):
            raise PowerError("invalid", "Choose a charging mode this battery offers.")
        await set_charge(mode, start=start)
        return {"chargeMode": mode}
    if type(limit) is int and limit in CHARGE_LIMITS and state.get("limit") is not None:
        await set_charge(str(limit), start=start)
        return {"chargeLimit": limit}
    raise PowerError("invalid", "Choose a level for charging to stop at.")


async def keep_charge(mode, limit, sys=SYS, units=root_units.UNITS, start=root_units.start):
    """Puts back a charge type or level chosen in Shale ("" and 0: none), quietly: some firmware (ASUS, Framework)
    forgets it at boot, and nobody asked for a password prompt at login. Nothing to do once the root helper is gone."""
    if not (mode or limit) or not root_units.installed(CHARGE_UNIT, units):
        return
    state = await asyncio.to_thread(charge_state, sys)
    if mode in state.get("modes", []) and mode != state["mode"]:
        await set_charge(mode, ask=False, start=start)
    if limit and state.get("limit") is not None and limit != state["limit"]:
        await set_charge(str(limit), ask=False, start=start)


async def profiles(props, sys=SYS, etc=ETC, units=root_units.UNITS):
    """The power modes as Control and Settings show them. `props` is the daemon's org.freedesktop.DBus.Properties:
    tuned-ppd serves these properties but leaves them out of introspection."""
    values = await props.call_get_all(PROFILES)
    tuned = read(etc / "tuned/ppd.conf")
    return {"active": values["ActiveProfile"].value, "profiles": [x["Profile"].value for x in values["Profiles"].value],
            # None: not tuned-ppd (e.g. power-profiles-daemon), so Shale's TuneD profiles don't apply.
            "tuned": None if tuned is None else "=shale-" in tuned,
            "max": firmware_custom(sys), "maxAvailable": root_units.installed(MAX_UNIT, units)}


async def activate(props, profile):
    from dbus_next import Variant
    await props.call_set(PROFILES, "ActiveProfile", Variant("s", profile))


async def set_profile(props, profile, sys=SYS):
    state = await profiles(props, sys)
    if profile not in state["profiles"]:
        raise PowerError("invalid", "Select an available power profile.")
    # Leaving Max performance for Performance: the daemon skips an unchanged profile, so step through Balanced to make
    # it write the firmware's own limits back.
    if firmware_custom(sys) and state["active"] == profile and "balanced" in state["profiles"]:
        await activate(props, "balanced")
    await activate(props, profile)


async def max_performance(props, sys=SYS, units=root_units.UNITS, start=root_units.start):
    """Performance, then the firmware limits at their highest. The helper refuses on battery."""
    if not root_units.installed(MAX_UNIT, units):
        raise PowerError("unavailable", "Install Max performance first: " + root_units.install_hint("install-power-max.py"))
    state = await profiles(props, sys)
    if "performance" in state["profiles"]:
        await activate(props, "performance")
    try:
        await start(MAX_UNIT, True, units)
    except (root_units.Missing, root_units.Failed):
        raise PowerError("failed", "Max performance needs the charger plugged in." if not charger_in(sys)
                         else "Could not raise the firmware power limits. See why: journalctl -u shale-power-max") from None
