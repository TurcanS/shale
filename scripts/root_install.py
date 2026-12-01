"""What Shale's root installers share: how they become root, how they copy a file that root will run, and how they
preview, install and remove a root helper made of a few files and systemd units. Each installer keeps only its own
files, its check that this computer can use it, and any steps of its own."""
import argparse
import os
from pathlib import Path
import subprocess
import sys
import tempfile

# What runs as root is named by absolute path: pkexec, used when there's no sudo, starts it with a clean environment.
PYTHON, SYSTEMCTL = '/usr/bin/python3', '/usr/bin/systemctl'
# sudo, what people install instead of it, then pkexec: the order install.sh uses too.
ROOT_TOOLS = ('/usr/bin/sudo', '/usr/bin/sudo-rs', '/usr/bin/doas', '/usr/bin/pkexec')
# Where a root helper's parts go. Root runs a root-owned copy of the helper, never the repository's (user-writable) file.
LIBEXEC = Path('/usr/local/libexec')
UNITS = Path('/etc/systemd/system')
RULES = Path('/etc/polkit-1/rules.d')


def root_tool():
    """The first of ROOT_TOOLS that is installed, or None."""
    return next((tool for tool in ROOT_TOOLS if os.path.exists(tool)), None)


def elevate(script, arguments, parser):
    """Runs `script` again as root with `arguments` (absolute paths only), through the first root tool installed."""
    tool = root_tool()
    if tool is None:
        parser.exit(1, 'Error: --apply needs root, and no sudo, doas or pkexec is installed. Run this as root.\n')
    if tool != ROOT_TOOLS[0]:
        print(f'sudo is not installed, so this uses {os.path.basename(tool)}.')
    sys.stdout.flush()
    os.execv(tool, [tool, PYTHON, str(script), *arguments])


def atomic_copy(source, target, mode=0o644):
    """Replaces `target` (a symlink there is replaced, never followed) with `source`, which must be a regular file."""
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


def files(*parts, root=Path('/')):
    """A helper's files as (name in its integration folder, target, mode): an executable goes to LIBEXEC, a unit to
    UNITS, a polkit rule to RULES. `root` moves them all under another folder, for a test."""
    table = []
    for name in parts:
        folder, mode = (RULES, 0o644) if name.endswith('.rules') else (UNITS, 0o644) if '.' in name else (LIBEXEC, 0o755)
        table.append((name, root / folder.relative_to('/') / name, mode))
    return tuple(table)


def writes(table):
    return [('UPDATE ' if target.exists() else 'CREATE ') + str(target) for _, target, _ in table]


def removes(table):
    return [f'REMOVE {target}' for _, target, _ in table]


def plan(steps, apply, verb='install'):
    """Prints what a run does; True when it should go ahead (--apply), else says how to."""
    for step in steps:
        print(step)
    if not apply:
        print(f'\nPreview only. Re-run with --apply to {verb}; it asks for your password through sudo.')
    return apply


def put(source, table):
    for name, target, mode in table:
        atomic_copy(source / name, target, mode)


def take(table):
    for _, target, _ in table:
        target.unlink(missing_ok=True)


def systemctl(*args, check=True):
    subprocess.run([SYSTEMCTL, *args], check=check)


def main(doc, script, install, remove):
    """The command line of a root helper's installer: preview, --apply (as root), --remove."""
    parser = argparse.ArgumentParser(description=doc)
    parser.add_argument('--apply', action='store_true')
    parser.add_argument('--remove', action='store_true')
    args = parser.parse_args()
    if args.apply and os.geteuid() != 0:
        elevate(script, ['--apply'] + (['--remove'] if args.remove else []), parser)
    try:
        remove(args.apply) if args.remove else install(args.apply)
    except (ValueError, OSError, subprocess.CalledProcessError) as exc:
        parser.exit(1, f'Error: {exc}\n')
