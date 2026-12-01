#!/usr/bin/env python3
"""Preview, install, or remove Shale's battery charging controls for laptops (--apply asks for your password through sudo)."""
from pathlib import Path
import sys

import root_install as root

SCRIPT = Path(__file__).resolve()
sys.path.insert(0, str(SCRIPT.parents[1] / 'helpers'))
import power  # noqa: E402  (the helper's own idea of which controls this battery has)

SOURCE = SCRIPT.parents[1] / 'integration/battery'
FILES = root.files('shale-charge', 'shale-charge@.service', '50-shale-charge.rules')

def install(apply):
    state = power.charge_state()
    if not (state['battery'] and (state['modes'] or state['limit'] is not None)):
        raise ValueError('This laptop\'s battery has no charging controls the kernel offers (charge_types or '
                         'charge_control_end_threshold), or this is a desktop.')
    if root.plan(root.writes(FILES) + ['RELOAD systemd'], apply):
        root.put(SOURCE, FILES)
        root.systemctl('daemon-reload')
        print(f'\nInstalled. Choose how the battery charges in Settings → Power. Remove: sudo python3 {SCRIPT} --remove --apply')

def remove(apply):
    if root.plan(root.removes(FILES) + ['RELOAD systemd'], apply, 'remove'):
        root.take(FILES)
        root.systemctl('daemon-reload')
        print('\nRemoved. The battery keeps the last charging mode and level until you change them elsewhere.')

if __name__ == '__main__':
    root.main(__doc__, SCRIPT, install, remove)
