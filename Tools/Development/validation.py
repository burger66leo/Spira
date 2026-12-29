#!/usr/bin/env python3
"""Project-owned intent routing over the existing pinned Devkit operations."""
import argparse
import fnmatch
import json
from pathlib import Path
import subprocess
import sys
import time
import uuid
import signal

from check_results import execute
from native_tests import LAYERS, select
from governance import native_inventory
from module_selection import select_modules

ROOT = Path(__file__).resolve().parents[2]
INTENTS = ('edit', 'handoff', 'qualify', 'release')


def changed_paths(root=ROOT):
    paths = set()
    for args in (['diff', '--name-only', '--no-renames', '-z'],
                 ['diff', '--cached', '--name-only', '--no-renames', '-z'],
                 ['ls-files', '--others', '--exclude-standard', '-z']):
        paths.update(subprocess.check_output(['git', *args], cwd=root).decode().split('\0'))
    return sorted(paths - {''})


def plan(intent, paths, policy):
    selected = set()
    reasons = {}
    for path in paths:
        if path.startswith('/') or '..' in Path(path).parts:
            raise ValueError(f'Expected a repository-relative path: {path}')
        matches = []
        for route in policy['routes']:
            if any(fnmatch.fnmatchcase(path, pattern) for pattern in route['paths']):
                matches.append(route)
                if route.get('terminal', False):
                    break
        if not matches:
            raise ValueError(f'Unclassified path; add an owning validation route: {path}')
        for route in matches:
            for node in route['nodes']:
                if INTENTS.index(policy['nodes'][node]['intent']) <= INTENTS.index(intent):
                    selected.add(node)
                    reasons.setdefault(node, set()).add(path)
    # Qualification is deliberately complete, including a clean committed tree.
    if intent in ('qualify', 'release'):
        selected.update(node for node, spec in policy['nodes'].items()
                        if INTENTS.index(spec['intent']) <= INTENTS.index(intent))
    nodes = [dict(id=node, **spec, reasons=sorted(reasons.get(node, [])))
             for node, spec in policy['nodes'].items() if node in selected]
    for node in list(nodes):
        if node['id'] != 'apple.tests':
            continue
        entries = native_inventory()
        if intent in ('qualify', 'release'):
            names = select(list(LAYERS), [])
            node.update(classes=names, tests=[entries[name] for name in names])
        else:
            node.update(select_modules(node['reasons'], entries=entries))
            if not node['classes']:
                nodes.remove(node)
                continue
        node['layers'] = [layer for layer in LAYERS if any(e['layer'] == layer for e in node['tests'])]
        # One combined execution, regardless of how many paths/layers selected it.
        node['argv'] = ['python3', 'Tools/Development/native_tests.py']
        if intent in ('qualify', 'release'):
            node['argv'] += ['--all']
        else:
            for name in node['classes']:
                node['argv'] += ['--class', name]
    return {'intent': intent, 'coverage': 'complete' if intent in ('qualify', 'release') else 'selected-paths',
            'paths': paths, 'nodes': nodes}


def static_check(paths, root=ROOT):
    from compiler_runtime import load_compiler
    load_compiler().syntax(paths, root)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=('plan', 'run', 'syntax'))
    parser.add_argument('--intent', choices=INTENTS, required=True)
    parser.add_argument('--path', action='append', help='Explicit repository-relative path; repeatable')
    args = parser.parse_args(argv)
    manifest = json.loads((ROOT / 'devkit-project.json').read_text())
    paths = sorted(set(args.path)) if args.path else changed_paths()
    if args.action == 'syntax':
        static_check(paths)
        return 0
    result = plan(args.intent, paths, manifest['validation'])
    print(json.dumps(result, indent=2), flush=True)
    if args.action == 'plan':
        return 0
    if not result['nodes']:
        raise ValueError('No changes selected; no validation was run')
    report = ROOT / '.build/validation' / str(uuid.uuid4())
    report.mkdir(parents=True)
    result.update(schemaVersion=1, status='running', results=[], durationSeconds=None)
    destination = report / 'result.json'
    destination.write_text(json.dumps(result, indent=2) + '\n')
    print(f'Validation evidence: {report}', flush=True)
    started = time.monotonic()
    try:
        for node in result['nodes']:
            print(f"Running {node['id']} ({node['kind']}, {node['layer']})", flush=True)
            if node['id'] == 'source.syntax':
                inputs = paths
                if result['coverage'] == 'complete':
                    tracked = subprocess.check_output(['git', 'ls-files', '-z'], cwd=ROOT).decode().split('\0')
                    inputs = sorted(set(tracked) | set(paths))
                command = ['python3', 'Tools/Development/validation.py', 'syntax', '--intent', args.intent]
                for path in inputs:
                    command += ['--path', path]
                result['results'].append(execute(node['id'], node['kind'], node['layer'], node['platform'],
                                                 command, selection=dict(paths=inputs)))
            else:
                # Discover before compilation, including source additions/deletions.
                selection = dict(paths=node['reasons'], layers=node.get('layers', []))
                if node['id'] == 'apple.tests':
                    selection['classes'] = node['classes']
                    selection['tests'] = node['tests']
                    selection['testReasons'] = node.get('testReasons', {})
                result['results'].append(execute(node['id'], node['kind'], node['layer'],
                                                 node['platform'], node['argv'], selection=selection,
                                                 native_results=node['id'] == 'apple.tests'))
        result['status'] = 'passed'
    except BaseException as error:
        result['status'] = 'failed'
        result['error'] = str(error)
        result['failedNode'] = node['id']
        if getattr(error, 'check_result', None) is not None:
            result['results'].append(error.check_result)
        raise
    finally:
        result['durationSeconds'] = round(time.monotonic() - started, 3)
        destination.write_text(json.dumps(result, indent=2) + '\n')
        print(f"Validation {result['status']}; coverage={result['coverage']}; {destination}", flush=True)

    return 0


def dev_check(argv):
    """Project-specific ./dev check intent options, separate from runtime options."""
    parser = argparse.ArgumentParser(prog='./dev check')
    parser.add_argument('intent', choices=INTENTS)
    parser.add_argument('--path', action='append', help='Repository-relative task path; repeatable')
    parser.add_argument('--plan', action='store_true', help='Preview selection without executing checks')
    args = parser.parse_args(argv)
    command = ['plan' if args.plan else 'run', '--intent', args.intent]
    for path in args.path or []:
        command += ['--path', path]
    return main(command)


if __name__ == '__main__':
    def interrupted(*_): raise KeyboardInterrupt('Validation interrupted')
    signal.signal(signal.SIGTERM, interrupted)
    try:
        raise SystemExit(dev_check(sys.argv[2:]) if sys.argv[1:2] == ['check'] else main())
    except (ValueError, SyntaxError, OSError, subprocess.CalledProcessError) as error:
        print(f'validation: {error}', file=sys.stderr)
        raise SystemExit(1)
