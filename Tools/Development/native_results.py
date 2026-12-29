"""Spira result projection over the explicitly adopted shared workspace runtime."""
import importlib.util
import json
from pathlib import Path
import time
import uuid

ROOT = Path(__file__).resolve().parents[2]


def workspace_runtime():
    loader = ROOT/'Tools/Development/lifecycle_runtime.py'
    spec = importlib.util.spec_from_file_location('spira_lifecycle_adapter', loader)
    adapter = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(adapter)
    return adapter.load_module()


def write_json(path, value):
    pending = path.with_suffix('.pending')
    pending.write_text(json.dumps(value, indent=2) + '\n')
    pending.replace(path)


def read_evidence(report, name, expected, errors):
    path = report/(name+'.json')
    if not path.is_file():
        return None
    try:
        value = json.loads(path.read_text())
        if not isinstance(value, expected) or (expected is list and any(not isinstance(row, dict) for row in value)):
            raise ValueError('Unexpected native evidence shape')
        return value
    except (ValueError, OSError) as error:
        errors.append(dict(file=path.name, error=str(error)))
        return None


def compact_results(workspace, check_report=None):
    """A damaged field cannot hide the remaining case/phase evidence."""
    results = []
    for report in sorted(workspace.glob('native-*')):
        errors = []
        selection = read_evidence(report, 'selection', dict, errors)
        completion = read_evidence(report, 'native-status', dict, errors)
        owner = (selection or {}).get('checkReport') or (completion or {}).get('checkReport')
        if check_report is not None and owner is not None and owner != check_report:
            continue
        entry = dict(runID=report.name)
        for name, value in (('selection', selection), ('completion', completion)):
            if value is not None:
                value.pop('checkReport', None)
                entry[name] = value
        for name in ('summary', 'inventory', 'phases'):
            value = read_evidence(report, name, list if name == 'phases' else dict, errors)
            if value is not None:
                entry[name] = value
        for phase in entry.get('phases', []):
            phase.pop('command', None)  # Commands contain ephemeral bundle/product paths.
        if errors:
            entry['evidenceErrors'] = errors
        results.append(entry)
    return results


def cleanup_complete(entries):
    return bool(entries) and all(entry.get('completion', {}).get('cleanupStatus') == 'completed' for entry in entries)


def workspace_needs_attention(workspace):
    return workspace.needs_attention()


def record_completion(report, status, environment):
    """The worker must finish its Xcode groups before the runner can acknowledge cleanup."""
    errors = []
    runner = read_evidence(report, 'runner-status', dict, errors)
    worker = read_evidence(report, 'worker-status', dict, errors)
    # A launcher can exit just before the worker atomically publishes its final phase data.
    deadline = time.monotonic() + 2
    while worker and worker.get('cleanupStatus') == 'running' and time.monotonic() < deadline:
        time.sleep(0.02)
        worker = read_evidence(report, 'worker-status', dict, errors)
    started = (report/'worker.json').exists()
    complete = not started or (runner and worker and runner.get('cleanupStatus') == worker.get('cleanupStatus') == 'completed')
    value = dict(status=status, cleanupStatus='completed' if complete and not errors else 'needsAttention',
                 checkReport=environment.get('SPIRA_CHECK_PARENT_REPORT'))
    if errors:
        value['evidenceErrors'] = errors
    write_json(report/'native-status.json', value)
    return value


def preserve_workspace(workspace, status):
    """The shared lifecycle owns retention, including expiry and recovery protection."""
    workspace.record_execution(status, stopped=False)
    workspace.retain('Native process cleanup could not be verified', name='cleanup')
    return dict(disposition='temporary', path=str(workspace.path), cleanupStatus='needsAttention')


def finish_workspace(workspace, status):
    """Direct native-script execution commits the same compact evidence before retiring raw."""
    if workspace.owner:
        workspace.record_execution(status, stopped=True)
        destination = workspace.project/'.build/check-results'/str(uuid.uuid4())/'result.json'
        destination.parent.mkdir(parents=True)
        value = dict(schemaVersion=1, operation='native-script', status=status,
                     native=compact_results(workspace.path), nativeCleanup='completed',
                     nativeResults=dict(disposition='pending', path=str(workspace.path)))
        write_json(destination, value)
        workspace.commit_summary(destination)
        outcome = workspace.finish(status)
        value['nativeResults'] = outcome
        write_json(destination, value)
        return outcome
    return workspace.finish(status)
