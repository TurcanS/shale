#!/usr/bin/env python3
"""Preview, install, or remove Shale's Max performance mode for Lenovo laptops (--apply asks for your password through sudo)."""
from pathlib import Path

import root_install as root

SCRIPT = Path(__file__).resolve()
SOURCE = SCRIPT.parents[1] / 'integration/power-max'
ATTRIBUTES = Path('/sys/class/firmware-attributes/lenovo-wmi-other-0/attributes')
FILES = root.files('shale-power-max', 'shale-power-max.service', '50-shale-power-max.rules')

def install(apply):
    if not ATTRIBUTES.is_dir():
        raise ValueError(f'This needs a Lenovo laptop with the lenovo-wmi-other driver ({ATTRIBUTES} is missing).')
    if root.plan(root.writes(FILES) + ['RELOAD systemd'], apply):
        root.put(SOURCE, FILES)
        root.systemctl('daemon-reload')
        print(f'\nInstalled. Pick Max performance in Control → Power. Remove: sudo python3 {SCRIPT} --remove --apply')

def remove(apply):
    if root.plan(root.removes(FILES) + ['RELOAD systemd'], apply, 'remove'):
        root.take(FILES)
        root.systemctl('daemon-reload')
        print('\nRemoved. Choose any power mode to put the firmware limits back.')

if __name__ == '__main__':
    root.main(__doc__, SCRIPT, install, remove)
