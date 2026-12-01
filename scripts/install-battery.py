#!/usr/bin/env python3
"""Preview, install, or remove Shale's battery charging controls for laptops (--apply asks for your password through sudo)."""
import argparse
import os
from pathlib import Path
import subprocess
import sys
import tempfile

SCRIPT = Path(__file__).resolve()
SOURCE = SCRIPT.parents[1] / 'integration/battery'
PYTHON, SYSTEMCTL = '/usr/bin/python3', '/usr/bin/systemctl'
ROOT_TOOLS = ('/usr/bin/sudo', '/usr/bin/sudo-rs', '/usr/bin/doas', '/usr/bin/pkexec')
# Root runs a root-owned copy of the helper, never the repository's (user-writable) file.
FILES = (
    ('shale-charge', Path('/usr/local/libexec/shale-charge'), 0o755),
    ('shale-charge@.service', Path('/etc/systemd/system/shale-charge@.service'), 0o644),
    ('50-shale-charge.rules', Path('/etc/polkit-1/rules.d/50-shale-charge.rules'), 0o644),
)

def controls():
    """True when a laptop battery has a control the helper sets: charge types, a stop level, or conservation mode."""
    for supply in Path('/sys/class/power_supply').glob('*'):
        try:
            if (supply / 'type').read_text().strip() != 'Battery':
                continue
            if (supply / 'scope').exists() and (supply / 'scope').read_text().strip() == 'Device':
                continue
        except OSError:
            continue
        if (supply / 'charge_types').exists() or (supply / 'charge_control_end_threshold').exists():
            return True
    return any(Path('/sys/bus/platform/drivers/ideapad_acpi').glob('*/conservation_mode'))

def atomic_copy(source, target, mode):
    if source.is_symlink() or not source.is_file():
        raise ValueError(f'Not a regular file: {source}')
    target.parent.mkdir(parents=True, exist_ok=True)
    fd, temporary = tempfile.mkstemp(dir=target.parent, prefix='.shale-')
    try:
        with os.fdopen(fd, 'wb') as stream:
            stream.write(source.read_bytes())
            stream.flush()
            os.fsync(stream.fileno())
        os.chmod(temporary, mode)
        os.replace(temporary, target)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)

def install(apply):
    if not controls():
        raise ValueError('This laptop\'s battery has no charging controls the kernel offers (charge_types or '
                         'charge_control_end_threshold), or this is a desktop.')
    for name, target, _ in FILES:
        print(('UPDATE ' if target.exists() else 'CREATE ') + str(target))
    print('RELOAD systemd')
    if not apply:
        print('\nPreview only. Re-run with --apply to install; it asks for your password through sudo.')
        return
    for name, target, mode in FILES:
        atomic_copy(SOURCE / name, target, mode)
    subprocess.run([SYSTEMCTL, 'daemon-reload'], check=True)
    print(f'\nInstalled. Choose how the battery charges in Settings → Power. Remove: sudo python3 {SCRIPT} --remove --apply')

def remove(apply):
    for _, target, _ in FILES:
        print(f'REMOVE {target}')
    print('RELOAD systemd')
    if not apply:
        print('\nPreview only. Re-run with --apply to remove; it asks for your password through sudo.')
        return
    for _, target, _ in FILES:
        target.unlink(missing_ok=True)
    subprocess.run([SYSTEMCTL, 'daemon-reload'], check=True)
    print('\nRemoved. The battery keeps the last charging mode and level until you change them elsewhere.')

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--apply', action='store_true')
    parser.add_argument('--remove', action='store_true')
    args = parser.parse_args()
    if args.apply and os.geteuid() != 0:
        tool = next((tool for tool in ROOT_TOOLS if os.path.exists(tool)), None)
        if tool is None:
            parser.exit(1, 'Error: --apply needs root, and no sudo, doas or pkexec is installed. Run this as root.\n')
        sys.stdout.flush()
        os.execv(tool, [tool, PYTHON, str(SCRIPT), '--apply'] + (['--remove'] if args.remove else []))
    try:
        remove(args.apply) if args.remove else install(args.apply)
    except (ValueError, OSError, subprocess.CalledProcessError) as exc:
        parser.exit(1, f'Error: {exc}\n')

if __name__ == '__main__':
    main()
