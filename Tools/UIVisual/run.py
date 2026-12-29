#!/usr/bin/env python3
"""Generated loader for an explicitly adopted immutable UI runtime. No downloads."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import types

ancestors = list(Path(__file__).resolve().parents)
owner = next((p for p in ancestors if (p / 'ui-visual-lock.json').is_file()), None)
if owner is None:
    raise SystemExit('UI runtime lock is missing; explicitly adopt the shared tool')
root = next((p for p in ancestors if (p / '.git').exists()), owner)
home = Path(os.environ.get('DEVKIT_HOME', '~/Library/Application Support/Devkit')).expanduser().resolve()


def resolve_bundle(lock_path):
    lock = json.loads(lock_path.read_text())
    digest = lock['bundleDigest']
    if lock.get('apiVersion') not in (1, 2) or hashlib.sha256(json.dumps(lock['files'], sort_keys=True).encode()).hexdigest() != digest:
        raise SystemExit('Invalid Apple runtime bundle identity')
    folder = home/'visual-runtimes'/digest
    for name, expected in lock['files'].items():
        path = folder/name
        if Path(name).name != name or path.is_symlink() or hashlib.sha256(path.read_bytes()).hexdigest() != expected:
            raise SystemExit('UI runtime is missing or changed; explicitly install the adopted artifact')
    return lock, folder


def project_pin(argv):
    boundary = argv.index('--') if '--' in argv else len(argv)
    if '--project' not in argv[:boundary]:
        return None
    index = argv.index('--project') + 1
    if index >= boundary:
        raise SystemExit('--project requires an absolute project path')
    project = Path(argv[index]).expanduser().resolve()
    candidates = [project/'ui-visual-lock.json', project/'.agents/skills/ui-screenshot-workflow/ui-visual-lock.json']
    declared = [path for path in candidates if path.is_file()]
    if len(declared) > 1:
        raise SystemExit('Ambiguous project Apple runtime pin')
    return declared[0] if declared else None


lock, runtime = resolve_bundle(project_pin(sys.argv[1:]) or owner/'ui-visual-lock.json')


def load_module(name):
    """Import an adopted module without executing the command-line entrypoint."""
    if name not in lock['files'] or Path(name).name != name:
        raise ValueError('Module is not in the adopted runtime')
    path = runtime / name
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != lock['files'][name]:
        raise ValueError('Adopted runtime module changed')
    if 'runtime_bundle.py' in lock['files']:
        inventory = {}
        data = (runtime/'runtime_bundle.py').read_bytes()
        if hashlib.sha256(data).hexdigest() != lock['files']['runtime_bundle.py']:
            raise ValueError('Adopted runtime dependency graph changed')
        exec(compile(data, 'runtime_bundle.py', 'exec'), inventory)
        return inventory['load_module'](runtime,name,files=lock['files'])
    # Old immutable bundles retain their original eager loader for rollback.
    names = [p for p in ('apple_runner.py', 'operation_lifecycle.py', 'execution_session.py', 'apple_compile.py',
                        'visual_governance.py', 'apple_visual.py', 'storescreens.py') if p in lock['files']]
    if 'temporary_results.py' in lock['files']:
        names.insert(1, 'temporary_results.py')
    previous = {Path(p).stem: sys.modules.get(Path(p).stem) for p in names}
    modules = {}
    try:
        for filename in names:
            path = runtime/filename
            module = types.ModuleType(Path(filename).stem)
            module.__file__ = str(path)
            modules[filename] = module
            sys.modules[Path(filename).stem] = module
            exec(compile(path.read_bytes(), str(path), 'exec'), module.__dict__)
        return modules[name]
    finally:
        for key, value in previous.items():
            if value is None:
                sys.modules.pop(key, None)
            else:
                sys.modules[key] = value


def main(visual=True):
    argv = sys.argv[1:]
    if not argv:
        argv = ['info'] if visual else ['--help']
    boundary = argv.index('--') if '--' in argv else len(argv)
    if visual and argv[0] != 'devices' and '--project' not in argv[:boundary]:
        if not (root / 'ui-visual.json').is_file() and not (root / '.agents/skills/ui-screenshot-workflow/ui-visual.json').is_file():
            raise SystemExit('Global UI skill requires --project /absolute/project')
        argv = argv[:1] + ['--project', str(root)] + argv[1:]
    selected = runtime
    pin = project_pin(argv)
    if pin:
        _, selected = resolve_bundle(pin)
    if visual and argv[0] == 'build': argv[0] = 'ui-build'
    os.execv(sys.executable, [sys.executable, str(selected / 'apple_runner.py')] + argv)


if __name__ == '__main__':
    main()
