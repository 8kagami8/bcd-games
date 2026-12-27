#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
# Copyright 2026 thebcd69 (BCD)
# BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.
"""The build of the preview app (app/BCDPreview), on the host.

tools/ui-preview.py --build-only builds it; --require-preview fails without xcrun.
Synthetic data only: no Steam, no device.
"""
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

root = Path(__file__).resolve().parents[2]
failures = 0


def require(condition, label):
    global failures
    print(('PASS: ' if condition else 'FAIL: ') + label)
    if not condition:
        failures += 1


# The preview app.
if shutil.which('xcrun'):
    with tempfile.TemporaryDirectory(prefix='bcd-settings-preview-') as tmp:
        built = subprocess.run([sys.executable, str(root / 'tools/ui-preview.py'), '--build-only', '--out', tmp],
                               capture_output=True, text=True)
        require(built.returncode == 0, 'the preview app builds (no screen touches the engine)'
                + ('' if built.returncode == 0 else ': ' + (built.stderr or built.stdout)[-2000:]))
else:
    require('--require-preview' not in sys.argv, 'the preview app builds (needs xcrun)')
    print('SKIP: no xcrun here, so the preview app was not built')

print(f'\ncheck-bcd-settings-accounts: {"all passed" if failures == 0 else f"{failures} failed"}')
sys.exit(1 if failures else 0)
