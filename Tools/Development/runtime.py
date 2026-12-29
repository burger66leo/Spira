#!/usr/bin/env python3
"""Generated adapter v1. Logic belongs to the pinned runtime, not this file."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import types

ROOT = Path(__file__).resolve().parents[2]
StorageError = ValueError


def read_lock():
    spec = json.loads((ROOT / 'devkit-project.json').read_text())
    return json.loads((ROOT / spec.get('toolLock', 'devkit-lock.json')).read_text())


def runtime_path(lock):
    base = Path(os.environ.get('DEVKIT_HOME', '~/Library/Application Support/Devkit')).expanduser()
    return base / 'runtimes' / lock['sha256'] / 'runtime.py'


def load_core():
    lock = read_lock(); path = runtime_path(lock)
    if not path.is_file(): raise ValueError('runtime missing; run ./dev bootstrap')
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != lock['sha256']: raise ValueError('runtime digest mismatch')
    core = types.ModuleType('devkit_runtime'); core.__file__ = str(path)
    exec(compile(data, str(path), 'exec'), core.__dict__)
    return core


def resolve_paths(repo, descriptor, host):
    return load_core().resolve_paths(repo, descriptor, host)


def project_paths(repo):
    return load_core().project_paths(repo)


def cache_lock(path):
    return load_core().cache_lock(path)


def main():
    args = sys.argv[1:]
    try:
        if args[:1] == ['bootstrap']:
            lock=read_lock()
            data=(Path(args[2]).read_bytes() if len(args)==3 and args[1]=='--source' else
                  subprocess.check_output(['gh','api',f"repos/{lock['repository']}/contents/{lock['path']}?ref={lock['commit']}",'-H','Accept: application/vnd.github.raw+json']))
            if hashlib.sha256(data).hexdigest()!=lock['sha256']: raise ValueError('runtime digest mismatch')
            target=runtime_path(lock);target.parent.mkdir(parents=True,exist_ok=True)
            temp=target.with_suffix('.tmp');temp.write_bytes(data);temp.replace(target)
            print('Installed pinned runtime '+lock['sha256']);return 0
        core=load_core()
        storage_verbs={'paths','path','configure','xcode-configure','migrate-host','exec'}
        return core.main(ROOT, ['storage',*args] if args and args[0] in storage_verbs else args)
    except (ValueError,OSError,KeyError,subprocess.CalledProcessError) as error:
        print('devkit: '+str(error),file=sys.stderr);return 1


if __name__=='__main__':
    raise SystemExit(main())
