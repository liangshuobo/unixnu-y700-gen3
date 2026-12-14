#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
import argparse
import os
import shutil
import subprocess
import sys
import tomllib
from pathlib import Path

DEVICE = Path(os.environ.get('UNIXNU_DEVICE') or Path(__file__).resolve().parents[1])
OVERLAY = DEVICE / 'firmware/overlay'
DEPLOYED = ('Platforms/Lenovo/tb321fuPkg', 'Resources/Configs/tb321fu.toml')


def git(path, *args):
    return subprocess.run(['git', '-C', str(path), *args], check=True, capture_output=True, text=True).stdout.strip()


def main():
    parser = argparse.ArgumentParser(
        prog='deploy-tb321fu-firmware-overlay.py',
        description='Deploy the tb321fu firmware overlay into the pinned uefi-sheng checkout.',
    )
    parser.add_argument('--uefi', type=Path, default=os.environ.get('UNIXNU_UEFI'))
    args = parser.parse_args()
    if args.uefi is None:
        parser.error('set UNIXNU_UEFI or pass --uefi')

    uefi = args.uefi.resolve()
    if not uefi.is_dir():
        raise SystemExit(f'{uefi} is not a directory')
    if (uefi / '.git').exists():
        expected = tomllib.loads((DEVICE / 'upstream.toml').read_text())['uefi']['commit']
        actual = git(uefi, 'rev-parse', 'HEAD')
        if actual != expected:
            raise SystemExit(f'{uefi} is at {actual}, not the uefi pin {expected}')

    package = uefi / DEPLOYED[0]
    if package.exists():
        shutil.rmtree(package)
    (uefi / DEPLOYED[1]).unlink(missing_ok=True)
    shutil.copytree(OVERLAY, uefi, dirs_exist_ok=True)
    count = sum(1 for path in OVERLAY.rglob('*') if path.is_file())
    print(f'deployed {count} overlay files to {uefi}')
    return 0


if __name__ == '__main__':
    sys.exit(main())
