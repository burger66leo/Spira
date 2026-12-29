#!/usr/bin/env python3
"""Generated offline loader for the explicitly pinned operation lifecycle capability."""
import hashlib
import json
import os
from pathlib import Path
import sys
import types

owner = next((path for path in Path(__file__).resolve().parents if (path/'devkit-lifecycle-lock.json').is_file()), None)
if owner is None:
    raise SystemExit('Operation lifecycle lock is missing; explicitly adopt it')
lock = json.loads((owner/'devkit-lifecycle-lock.json').read_text())
if lock.get('schemaVersion') != 1 or lock.get('apiVersion') != 1:
    raise SystemExit('Unsupported operation lifecycle lock')
digest = hashlib.sha256(json.dumps(lock['files'], sort_keys=True).encode()).hexdigest()
if digest != lock.get('bundleDigest'):
    raise SystemExit('Operation lifecycle bundle identity differs')
runtime = Path(os.environ.get('DEVKIT_HOME', '~/Library/Application Support/Devkit')).expanduser().resolve()/'lifecycle-runtimes'/digest
for name, expected in lock['files'].items():
    path = runtime/name
    if Path(name).name != name or path.is_symlink() or hashlib.sha256(path.read_bytes()).hexdigest() != expected:
        raise SystemExit('Operation lifecycle artifact is missing or changed; install the pinned version')


def load_module(name='operation_lifecycle.py'):
    if name not in lock['files'] or not name.endswith('.py'):
        raise ValueError('Module is not part of the adopted lifecycle capability')
    path = runtime/name
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != lock['files'][name]:
        raise ValueError('Lifecycle artifact changed')
    module = types.ModuleType('devkit_operation_lifecycle')
    module.__file__ = str(path)
    exec(compile(data, str(path), 'exec'), module.__dict__)
    return module


if __name__ == '__main__':
    os.execv(sys.executable, [sys.executable, str(runtime/'operation_lifecycle.py'), *sys.argv[1:]])
