#!/usr/bin/env python3
"""Preview, install, or remove Wi-Fi power saving that follows the power mode (--apply asks for your password through sudo)."""
import os
from pathlib import Path
import subprocess

import root_install as root

SCRIPT = Path(__file__).resolve()
SOURCE = SCRIPT.parents[1] / 'integration/wifi-power'
UNITS = ('shale-wifi-power.path', 'shale-wifi-power.service')
FILES = root.files('shale-wifi-power', 'shale-wifi-power.service', 'shale-wifi-power.path')
RUNTIME_CONF = Path('/run/NetworkManager/conf.d/50-shale-wifi-power.conf')
# Fixed settings that would override the mode's choice; offered for removal.
FIXED = (
    Path('/etc/NetworkManager/conf.d/wifi-powersave-off.conf'),
    Path('/etc/modprobe.d/rtw89-powersave-off.conf'),
)

def install(apply):
    if not any((Path('/sys/class/net') / name / 'phy80211').exists() for name in os.listdir('/sys/class/net')):
        raise ValueError('No Wi-Fi card found.')
    fixed = [path for path in FIXED if path.exists()]
    steps = root.writes(FILES) + [f'REMOVE {path} (a fixed setting that would override the power mode)' for path in fixed]
    if root.plan(steps + ['ENABLE ' + ' '.join(UNITS)], apply):
        root.put(SOURCE, FILES)
        for path in fixed:
            path.unlink(missing_ok=True)
        root.systemctl('daemon-reload')
        # reenable, not enable: an older install's boot link (multi-user.target) must go, or its ordering cycle stays.
        root.systemctl('reenable', *UNITS)
        root.systemctl('start', 'shale-wifi-power.path')
        root.systemctl('start', 'shale-wifi-power.service')
        print(f'\nInstalled. Check it: journalctl -u shale-wifi-power -n 5. Remove: sudo python3 {SCRIPT} --remove --apply')

def remove(apply):
    steps = ['DISABLE ' + ' '.join(UNITS)] + root.removes(FILES) + [f'REMOVE {RUNTIME_CONF}', 'RELOAD systemd, NetworkManager']
    if root.plan(steps, apply, 'remove'):
        root.systemctl('disable', '--now', *UNITS, check=False)
        root.take(FILES)
        RUNTIME_CONF.unlink(missing_ok=True)
        root.systemctl('daemon-reload')
        subprocess.run(['nmcli', 'general', 'reload', 'conf'], check=False)
        print('\nRemoved. NetworkManager uses its own power saving setting again from the next connection.')

if __name__ == '__main__':
    root.main(__doc__, SCRIPT, install, remove)
