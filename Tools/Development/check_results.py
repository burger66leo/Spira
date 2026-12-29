#!/usr/bin/env python3
"""Retain a common result envelope for project checks and compiler operations."""
import argparse
from datetime import datetime, timezone
import json
import os
import codecs
import selectors
import signal
import platform as host_platform

from governance_controls import source_state
from native_results import workspace_runtime, compact_results, cleanup_complete, preserve_workspace, workspace_needs_attention
from pathlib import Path
import re
import subprocess
import sys
import time
import uuid

ROOT = Path(__file__).resolve().parents[2]


def test_count(output):
    # SwiftPM may run several test products, each with its own outer total.
    bundles = list(re.finditer(r"Test Suite '([^'\n]+\.xctest)' (?:passed|failed)[^\n]*\n\s*Executed (\d+) tests?", output))
    if bundles and not re.search(r'Native tests:|Ran \d+ tests? in|^# pass ', output[bundles[-1].end():], re.M):
        names = [match[1] for match in bundles]
        if len(names) != len(set(names)):
            raise ValueError('Repeated test products require distinct retained attempts')
        return sum(int(match[2]) for match in bundles)
    # The final suite total wins over nested XCTest suites.
    patterns = (r'Native tests: (\d+) passed', r'Executed (\d+) tests?, with',
                r'Ran (\d+) tests? in', r'^# pass (\d+)\s*$')
    candidates = [(match.start(), int(match[1])) for pattern in patterns for match in re.finditer(pattern, output, re.M)]
    # SwiftPM can run multiple XCTest bundles, each with its own final All-tests total.
    # Sum those final totals, without counting each nested suite a second time.
    totals = list(re.finditer(r"Test Suite 'All tests' (?:passed|failed)[^\n]*\n\s*Executed (\d+) tests?, with", output))
    if totals:
        candidates.append((totals[-1].end() - 1, sum(int(match[1]) for match in totals)))
    return max(candidates)[1] if candidates else None



def skipped_count(output):
    # Only summaries count; a test method whose name includes "skip" is not a skip.
    patterns = (r'Native tests: \d+ passed, (\d+) skipped', r'^# skipped (\d+)$', r'\bskipped=(\d+)')
    matches = [m for pattern in patterns for m in re.finditer(pattern, output, re.M)]
    return int(max(matches, key=lambda m: m.start())[1]) if matches else len(re.findall(r'^Test Case .+ skipped(?: \(|\.)',output,re.M))


def live_group(group):
    # A reaped group needs no system-wide process scan. ps can block on
    # unrelated tasks in uninterruptible I/O even after our command exits.
    try:
        os.killpg(group, 0)
    except ProcessLookupError:
        return []
    except PermissionError:
        pass  # Still need to distinguish zombies from live members.
    rows = subprocess.check_output(['ps','-axo','pgid=,pid=,stat='], text=True)
    return [line for line in rows.splitlines() if len(line.split()) == 3
            and line.split()[0] == str(group) and not line.split()[2].startswith('Z')]


def signal_group(group, number):
    try:
        os.killpg(group, number)
    except ProcessLookupError:
        pass
    except PermissionError:
        # The last live member can exit between cleanup signals. Never dismiss a
        # denied signal unless a fresh process snapshot proves no live members remain.
        if live_group(group):
            raise


def run_logged(argv, root, environment, log, timeout, cancel_grace=3):
    """Bound one owned process group, streaming output without blocking timeout checks."""
    process = subprocess.Popen(argv, cwd=root, env=environment, stdout=subprocess.PIPE,
                               stderr=subprocess.STDOUT, start_new_session=True)
    started = time.monotonic()
    decoder = codecs.getincrementaldecoder('utf-8')(errors='replace')
    try:
        with selectors.DefaultSelector() as selector:
            selector.register(process.stdout, selectors.EVENT_READ)
            while selector.get_map():
                if time.monotonic()-started > timeout:
                    raise subprocess.TimeoutExpired(argv, timeout)
                for key, _ in selector.select(0.1):
                    data = os.read(key.fd, 65536)
                    if not data:
                        selector.unregister(key.fileobj)
                        continue
                    text = decoder.decode(data)
                    log.write(text); log.flush(); print(text, end='', flush=True)
        tail = decoder.decode(b'', final=True)
        log.write(tail); print(tail, end='', flush=True)
        code = process.wait(timeout=max(0.01, timeout-(time.monotonic()-started)))
        # Detached process groups require their owning domain harness. Never guess by name.
        if live_group(process.pid):
            raise ValueError('Check left live processes in its owned process group')
        return code
    except BaseException as error:
        signal_group(process.pid, signal.SIGTERM)
        try: process.wait(timeout=cancel_grace)
        except subprocess.TimeoutExpired:
            error.native_cleanup_incomplete = True
            signal_group(process.pid, signal.SIGKILL)
            process.wait(timeout=3)
        # A terminated group leader does not prove its descendants exited.
        signal_group(process.pid, signal.SIGKILL)
        raise
    finally:
        process.stdout.close()


def write_result(destination, result):
    pending = destination.with_suffix('.pending')
    pending.write_text(json.dumps(result, indent=2) + '\n')
    pending.replace(destination)


def execute(operation, kind, layer, platform, argv, root=ROOT, selection=None, timeout=None, native_results=False):
    defaults = dict(static=120, compile=1200, test=600, diagnostic=1800)
    manifest = root/'devkit-project.json'
    governance = json.loads(manifest.read_text()).get('testGovernance', {}) if manifest.is_file() else {}
    policy = governance.get('controls', {})
    timeout = timeout if timeout is not None else policy.get('timeouts', {}).get(kind, defaults[kind])
    report = root / '.build/check-results' / str(uuid.uuid4())
    report.mkdir(parents=True)
    result = dict(schemaVersion=1, operation=operation, kind=kind, layer=layer,
                  platform=platform, command=argv, selection=selection,
                  startedAt=datetime.now(timezone.utc).isoformat(), status='running',
                  durationSeconds=None, exitCode=None, executedTests=None,
                  log=str(report / 'output.log'), timeoutSeconds=timeout, timedOut=False,
                  sourceState=source_state(root), owner=governance.get('operationOwners',{}).get(operation),
                  lane='local' if kind=='test' and operation in governance.get('operationOwners',{}) else None, host=dict(system=host_platform.system(),release=host_platform.release(),architecture=host_platform.machine()))
    try:
        result['revision'] = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=root, stderr=subprocess.DEVNULL, text=True).strip()
        result['dirty'] = bool(subprocess.check_output(['git', 'status', '--porcelain'], cwd=root, stderr=subprocess.DEVNULL, text=True).strip())
    except subprocess.CalledProcessError:
        result.update(revision=None, dirty=None)
    destination = report / 'result.json'
    write_result(destination, result)
    print(f'Check evidence: {report}', flush=True)
    started = time.monotonic()
    code = 1
    workspace = None
    environment = dict(os.environ, SPIRA_CHECK_PARENT_REPORT=str(destination))
    try:
        if native_results:
            workspace = workspace_runtime().ResultWorkspace(root, environment)
            workspace.__enter__()
            environment = workspace.environment
        with (report / 'output.log').open('w') as log:
            code = run_logged(argv, root, environment, log, timeout, cancel_grace=12 if native_results else 3)
        output = (report / 'output.log').read_text()
        result['artifacts'] = re.findall(r'^Native test evidence: (.+)$', output, re.MULTILINE)
        if kind == 'test':
            result['executedTests'] = test_count(output)
            result['skippedTests'] = skipped_count(output)
            if code == 0 and not result['executedTests']:
                raise ValueError(f'{operation}: missing or empty executed-test result')
        if workspace:
            result['native'] = compact_results(workspace.path, str(destination))
            if any(entry.get('evidenceErrors') for entry in result['native']):
                raise ValueError('Malformed native result evidence; see native.evidenceErrors')
            if not result['native'] or any(entry.get('inventory', {}).get('status') != 'passed' for entry in result['native']):
                raise ValueError('Missing or failed validated native inventory')
        if kind == 'test' and result['skippedTests']:
            approved = sum(len(entry.get('inventory', {}).get('approvedSkips', [])) for entry in result.get('native', []))
            for artifact in result['artifacts']:
                path = Path(artifact)/'inventory.json'
                if path.resolve().is_relative_to((root/'.build/native-tests').resolve()) and path.is_file():
                    inventory = json.loads(path.read_text())
                    if inventory.get('status') == 'passed': approved += len(inventory.get('approvedSkips', []))
            if result['skippedTests'] != approved:
                raise ValueError('Unexpected skipped tests; native exceptions require validated quarantine')
        if not result['artifacts'] and not result.get('native') and re.search(r'expected failures[=:]\s*[1-9]|[1-9]\d* expected failures?|XCTExpectFailure.*expected failure', output, re.I):
            raise ValueError('Unexpected expected failures in ordinary tests')
        if code:
            raise subprocess.CalledProcessError(code, argv)
        result['status'] = 'passed'
    except BaseException as error:
        result['status'] = 'failed'
        result['timedOut'] = isinstance(error, subprocess.TimeoutExpired)
        output = (report/'output.log').read_text() if (report/'output.log').exists() else ''
        result['failureCategory'] = 'timeout' if result['timedOut'] else 'resource-busy' if re.search(r'^devkit: BUILD_BUSY: ',output,re.M) else 'interrupted' if isinstance(error,KeyboardInterrupt) else 'check-failure'
        result['error'] = str(error)
        if native_results and getattr(error, 'native_cleanup_incomplete', False):
            result['nativeCleanup'] = 'needsAttention'
        error.check_result = result
        raise
    finally:
        if workspace is not None and getattr(workspace, 'path', None):
            try:
                result['native'] = compact_results(workspace.path, str(destination))
                phase_timeout = any(phase.get('timedOut') is True for entry in result['native'] for phase in entry.get('phases', []))
                result['timedOut'] = result['timedOut'] or phase_timeout
                if result.get('failureCategory') == 'check-failure':
                    if phase_timeout:
                        result['failureCategory'] = 'timeout'
                    elif any(entry.get('evidenceErrors') for entry in result['native']):
                        result['failureCategory'] = 'native-evidence'
                result['durationSeconds'] = round(time.monotonic() - started, 3)
                result['exitCode'] = code if code else (0 if result['status'] == 'passed' else 1)
                result['nativeResults'] = dict(disposition='pending', path=str(workspace.path))
                # Commit the compact evidence before disposing any raw results.
                write_result(destination, result)
                outcome = 'cancelled' if result.get('failureCategory') == 'interrupted' else result['status']
                if (cleanup_complete(result['native']) and result.get('nativeCleanup') != 'needsAttention'
                        and not workspace_needs_attention(workspace)):
                    result['nativeCleanup'] = 'completed'
                    workspace.record_execution(outcome, stopped=True)
                    workspace.commit_summary(destination)
                    result['nativeResults'] = workspace.finish(outcome)
                    if not workspace.owner:
                        result['nativeResults'] = dict(disposition='parent-owned', path=None)
                else:
                    result['status'] = 'failed'
                    if outcome == 'passed':
                        outcome = 'failed'
                        result.update(failureCategory='cleanup-incomplete', error='Native cleanup could not be verified')
                    result['nativeCleanup'] = 'needsAttention'
                    result['nativeResults'] = preserve_workspace(workspace, outcome)
            except BaseException as storage_error:
                workspace.retain('Native result custody failed; recover without rerunning tests')
                result.update(status='failed', error=str(storage_error),
                              failureCategory='interrupted' if isinstance(storage_error, KeyboardInterrupt) else 'result-storage')
                result['nativeResults'] = dict(disposition='temporary', path=str(workspace.path), error=str(storage_error))
                storage_error.check_result = result
                raise
            finally:
                workspace.__exit__(KeyboardInterrupt if result.get('failureCategory') == 'interrupted' else None, None, None)
                # Persist even when saving fails; never report a test pass with lost evidence.
                result['durationSeconds'] = round(time.monotonic() - started, 3)
                result['exitCode'] = code if code else (0 if result['status'] == 'passed' else 1)
                write_result(destination, result)
                print(f'Native result storage: {json.dumps(result["nativeResults"])}', flush=True)
        result['durationSeconds'] = round(time.monotonic() - started, 3)
        result['exitCode'] = code if code else (0 if result['status'] == 'passed' else 1)
        write_result(destination, result)
        print(f"{operation}: {result['status']} ({result['durationSeconds']}s); {destination}", flush=True)
    if result['status'] != 'passed':
        error = ValueError(result.get('error', 'Native cleanup could not be verified'))
        error.check_result = result
        raise error
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--native-results', action='store_true')
    parser.add_argument('--operation', required=True)
    parser.add_argument('--kind', choices=('static', 'compile', 'test', 'diagnostic'), required=True)
    parser.add_argument('--layer', required=True)
    parser.add_argument('--platform', required=True)
    parser.add_argument('command', nargs=argparse.REMAINDER)
    args = parser.parse_args()
    command = args.command[1:] if args.command[:1] == ['--'] else args.command
    if not command:
        parser.error('a command is required')
    if os.environ.get('SPIRA_CHECK_PARENT_REPORT'):
        # The enclosing intent node already owns the common envelope and log.
        raise SystemExit(subprocess.run(command, cwd=ROOT).returncode)
    execute(args.operation, args.kind, args.layer, args.platform, command, native_results=args.native_results)


if __name__ == '__main__':
    def interrupted(*_):raise KeyboardInterrupt('Check interrupted')
    signal.signal(signal.SIGTERM, interrupted)
    try:
        main()
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        print(error, file=sys.stderr)
        raise SystemExit(1)
