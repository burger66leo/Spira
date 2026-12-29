#!/usr/bin/env python3
"""Build and execute XCTest under one owning compiler-storage lease."""
import json
from pathlib import Path
import subprocess
import sys
import time
import signal

from native_results import write_json


def run_xcode(command, cwd, timeout):
    from compiler_runtime import load_compiler
    return load_compiler().run(command, cwd=cwd, timeout=timeout, check=False)


def execute_phases(spec, runner=run_xcode, clock=time.monotonic):
    report = Path(spec['report'])
    phases = []
    worker = dict(status='running', cleanupStatus='running')
    write_json(report/'worker-status.json', worker)
    try:
        order = [('compile', 'build-for-testing', 'Build.xcresult')]
        if spec.get('freshProducts'):order.append(('compile-warm', 'build-for-testing', 'WarmBuild.xcresult'))
        order.append(('execution', 'test-without-building', 'Tests.xcresult'))
        for phase, action, bundle in order:
            command = [*spec['command'], '-resultBundlePath', str(report / bundle),
                       *spec['selection'], *(spec.get('testArguments',[]) if phase=='execution' else []), action]
            started = clock()
            record = dict(phase=phase, command=command, status='running', durationSeconds=None,
                          cacheState='existing-products' if phase in ('compile-warm','execution') else spec.get('cacheState','uncontrolled'), environment=spec.get('environment'))
            phases.append(record)
            try:
                code = runner(command, cwd=spec['root'], timeout=spec['timeouts']['compile' if phase.startswith('compile') else 'execution']).returncode
                record.update(exitCode=code, status='passed' if code == 0 else 'failed')
                if code:
                    raise subprocess.CalledProcessError(code, command)
            except BaseException as error:
                record.update(status='failed', error=str(error), timedOut=isinstance(error, subprocess.TimeoutExpired))
                raise
            finally:
                record['durationSeconds'] = round(clock() - started, 3)
    except BaseException as error:
        worker.update(status='cancelled' if isinstance(error, KeyboardInterrupt) else 'failed',
                      cleanupStatus='needsAttention' if (getattr(error, 'native_cleanup_incomplete', False) or getattr(error, 'producer_cleanup', {}).get('status') == 'needsAttention') else 'completed')
        raise
    else:
        worker.update(status='passed', cleanupStatus='completed')
    finally:
        write_json(report/'phases.json', phases)
        write_json(report/'worker-status.json', worker)
    return phases


if __name__ == '__main__':
    def interrupted(*_):raise KeyboardInterrupt('Native worker interrupted')
    signal.signal(signal.SIGTERM, interrupted)
    execute_phases(json.loads(Path(sys.argv[1]).read_text()))
