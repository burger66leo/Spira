#!/usr/bin/env python3
"""Check a compiled app/test/preview bundle through Foundation, not catalog fallbacks."""
from pathlib import Path
import subprocess
import sys
ROOT = Path(__file__).resolve().parents[2]
probe = ROOT / '.build/localization-work/bundle-probe'
probe.parent.mkdir(parents=True, exist_ok=True)
source = ROOT / 'Tools/Localization/verify_bundle.swift'
if not probe.exists() or source.stat().st_mtime > probe.stat().st_mtime:
    subprocess.run(['swiftc', '-parse-as-library', str(source), '-o', str(probe)], check=True)
for bundle in sys.argv[1:]:
    subprocess.run([str(probe), str(Path(bundle).resolve()), str(ROOT / "Spira/Resources/Localization")], check=True)
if len(sys.argv) == 1: sys.exit('Usage: verify_bundle.py app-or-test-bundle [...]')
