"""Shale's root helpers, as the shell starts them: small systemd units that scripts/install-*.py install root-owned,
with a polkit rule that lets a wheel user at the active session start them without a password. A unit takes no input,
or an instance name its helper checks."""
import asyncio
from pathlib import Path

UNITS = Path("/etc/systemd/system")
# The installed shell folder; its SOURCE file names the checkout it was installed from.
SHELL_FOLDER = Path(__file__).resolve().parents[1]


class Missing(Exception):
    """The unit isn't installed."""


class Failed(Exception):
    """The unit ran and refused, failed or took too long; its journal says why."""


def unit_file(unit):
    """The file a unit runs from: shale-charge@80.service runs from the template shale-charge@.service."""
    name, at, rest = unit.partition("@")
    return name + "@" + rest[rest.index("."):] if at else unit


def installed(unit, units=UNITS):
    return (units / unit_file(unit)).exists()


async def systemctl(*args, timeout=120):
    """systemctl's exit status; a run past `timeout` seconds is stopped and fails."""
    try:
        process = await asyncio.create_subprocess_exec("systemctl", *args, stdin=asyncio.subprocess.DEVNULL,
                                                       stdout=asyncio.subprocess.DEVNULL, stderr=asyncio.subprocess.DEVNULL)
    except OSError:
        raise Failed("systemctl isn't installed.") from None
    try:
        return await asyncio.wait_for(process.wait(), timeout)
    except (asyncio.TimeoutError, asyncio.CancelledError) as error:
        # A request cancelled (or the helper stopping) takes its systemctl, and any password prompt, with it.
        try:
            process.kill()
        except ProcessLookupError:
            pass
        await asyncio.shield(process.wait())
        if isinstance(error, asyncio.CancelledError):
            raise
        raise Failed(f"systemctl {' '.join(args)} took too long.") from None


async def start(unit, ask=True, units=UNITS, systemctl=systemctl):
    """Starts a root unit and waits for it. Without ask, a missing polkit rule fails instead of bringing up a password
    prompt (for starts the user didn't ask for, such as at login); with it, the prompt gets two minutes."""
    if not installed(unit, units):
        raise Missing(unit)
    if await systemctl(*(() if ask else ("--no-ask-password",)), "start", unit):
        raise Failed(unit)


def installer(script, folder=SHELL_FOLDER):
    """The path of scripts/<script> in this checkout, or in the one an installed shell came from (its SOURCE file);
    "" when neither has it."""
    folders = [folder]
    try:
        folders.append(Path((folder / "SOURCE").read_text().strip()))
    except OSError:
        pass
    return next((str(path) for base in folders if (path := base / "scripts" / script).is_file()), "")


def install_hint(script, folder=SHELL_FOLDER):
    return f"sudo python3 {installer(script, folder) or 'scripts/' + script} --apply"
