#!/usr/bin/env python3
"""Run explicit native test layers/classes with guarded storage and retained results."""
import argparse
from collections import Counter
import json
from pathlib import Path
import re
import subprocess
import sys
import math
import os
import signal

from native_results import workspace_runtime, write_json, record_completion, preserve_workspace, workspace_needs_attention, finish_workspace

ROOT = Path(__file__).resolve().parents[2]
from governance import LAYERS, native_inventory, feature_classes, native_sources, policy
from governance_controls import check_cases, require_desktop, source_state, run_compensations
TEST_CLASS = re.compile(r'\b(?:final\s+)?class\s+(\w+)\s*:\s*XCTestCase\b')


def discover(root=ROOT):
    return {name: source['layer'] for name, source in native_sources(root).items()}


def select(layers, names, root=ROOT):
    classes = discover(root)
    unknown = set(names) - classes.keys()
    if unknown:
        raise ValueError('Unknown test classes: ' + ', '.join(sorted(unknown)))
    selected = set(names) | {name for name, layer in classes.items() if layer in layers}
    selected = {name for name in selected if classes[name] != 'Diagnostics' or name in names}
    if not selected:
        raise ValueError('No native test classes selected')
    if any(classes[name] == 'Diagnostics' for name in selected):
        raise ValueError('Diagnostics require their explicit profile-store workflow command')
    return sorted(selected)


def validate_result(result):
    if (result.get('result') != 'Passed' or result.get('passedTests', 0) <= 0
            or result.get('failedTests') != 0):
        raise ValueError('Native test result is empty or failed')


def validate_inventory(summary, tree, expected, targets=None, metadata=None, controls=None, allowed_skips=()):
    """Require terminal cases, matching totals, declared skips and measured budgets."""
    targets = targets or {name: "SpiraTests" for name in expected}
    inventory = {'expectedClasses': sorted(expected), 'observedClasses': [],
                 'cases': [], 'status': 'failed'}

    def fail(message):
        inventory['error'] = message
        error = ValueError(message)
        error.inventory = inventory
        raise error

    if not expected or len(expected) != len(set(expected)):
        fail('Expected native selection is empty or duplicated')
    cases = {}
    counts = Counter()
    details = {}
    observed = set()

    def visit(node, bundle=None):
        if not isinstance(node, dict):
            fail('Malformed xcresult test node')
        if node.get('nodeType') in ('Unit test bundle', 'UI test bundle'):
            bundle = node.get('name')
        if node.get('nodeType') == 'Test Case':
            identifier = node.get('nodeIdentifier')
            if (not isinstance(identifier, str) or '/' not in identifier
                    or not all(identifier.split('/', 1))):
                fail('Unexpected bundle or missing native test-case identity')
            if bundle not in set(targets.values()) or (identifier.split('/')[0] in targets and bundle != targets[identifier.split('/')[0]]):
                fail('Unexpected bundle in native test inventory')
            if identifier in cases:
                fail('Duplicate xcresult test-case identity: ' + identifier)
            status = node.get('result')
            if status not in ('Passed', 'Failed', 'Skipped', 'Expected Failure'):
                fail('Native test case has no terminal result: ' + identifier)
            cases[identifier] = status
            entry = (metadata or {}).get(identifier.split('/')[0], {})
            details[identifier] = dict(durationSeconds=node.get('durationInSeconds'), target=bundle,
                                       **{key: entry[key] for key in ('owner','layer','lane') if key in entry})
            counts[status] += 1
            observed.add(identifier.split('/')[0])
        children = node.get('children', [])
        if not isinstance(children, list):
            fail('Malformed xcresult children')
        for child in children:
            visit(child, bundle)

    nodes = tree.get('testNodes') if isinstance(tree, dict) else None
    if not isinstance(nodes, list):
        fail('Missing xcresult test inventory')
    for node in nodes:
        visit(node)
    inventory.update(observedClasses=sorted(observed),
                     cases=[{'id': key, 'result': value, **details[key]} for key, value in sorted(cases.items())])
    missing, unexpected = set(expected) - observed, observed - set(expected)
    if missing or unexpected:
        fail(f'Native selection mismatch: missing={sorted(missing)}, unexpected={sorted(unexpected)}')
    if metadata:
        declared = {method for name in expected for method in metadata[name]['methods']}
        if set(cases) != declared:
            fail(f'Native method mismatch: missing={sorted(declared - set(cases))}, unexpected={sorted(set(cases) - declared)}')
    fields = {'Passed': 'passedTests', 'Failed': 'failedTests',
              'Skipped': 'skippedTests', 'Expected Failure': 'expectedFailures'}
    for status, field in fields.items():
        count = summary.get(field, 0)
        if type(count) is not int or count < 0 or count != counts[status]:
            fail('Native inventory/summary count mismatch: ' + field)
    if type(summary.get('totalTestCount')) is not int or summary['totalTestCount'] != len(cases):
        fail('Native inventory/summary total count mismatch')
    try:
        validate_result(summary)
        check_cases(inventory['cases'], controls, allowed_skips)
    except ValueError as error:
        fail(str(error))
    inventory['approvedSkips'] = [c['id'] for c in inventory['cases'] if c['result']=='Skipped' and c['id'] in allowed_skips]
    inventory['status'] = 'passed'
    return inventory


def run_owned(command, root, environment, log):
    from compiler_runtime import load_compiler
    report = Path(log.name).parent
    write_json(report/'runner-status.json', dict(cleanupStatus='running'))
    failure = None
    try:
        # Phase budgets remain in the worker; this bounds the whole runner lifetime.
        return load_compiler().run(command, cwd=root, env=environment, stdout=log,
            stderr=subprocess.STDOUT, timeout=7200, grace=10, check=False)
    except BaseException as error:
        failure = error
        raise
    finally:
        cleanup = getattr(failure, 'producer_cleanup', {}).get('status', 'completed')
        write_json(report/'runner-status.json', dict(cleanupStatus=cleanup))


def run(names, root=ROOT, explicit=False, fresh_products=False):
    runtime = workspace_runtime()
    with runtime.ResultWorkspace(root) as workspace:
        report = workspace.directory('native')
        write_json(report/'native-status.json', dict(status='running', cleanupStatus='running',
                   checkReport=workspace.environment.get('SPIRA_CHECK_PARENT_REPORT')))
        try:
            _run(names, root, report, explicit, fresh_products, workspace.environment)
        except BaseException as error:
            status = 'cancelled' if isinstance(error, KeyboardInterrupt) else 'failed'
            completion = record_completion(report, status, workspace.environment)
            outcome = (finish_workspace(workspace, status) if completion['cleanupStatus'] == 'completed' and not workspace_needs_attention(workspace)
                       else preserve_workspace(workspace, status))
            print(f'Native result storage: {json.dumps(outcome)}', flush=True)
            raise
        completion = record_completion(report, 'passed', workspace.environment)
        if completion['cleanupStatus'] != 'completed' or workspace_needs_attention(workspace):
            outcome = preserve_workspace(workspace, 'failed')
            print(f'Native result storage: {json.dumps(outcome)}', flush=True)
            raise RuntimeError('Native cleanup could not be verified')
        outcome = finish_workspace(workspace, 'passed')
        print(f'Native result storage: {json.dumps(outcome)}', flush=True)


def _run(names, root, report, explicit=False, fresh_products=False, environment=None):
    excluded = []
    if names is None:
        classes = discover(root)
        if not any(layer != 'Diagnostics' for layer in classes.values()):
            raise ValueError('No ordinary native test classes discovered')
        excluded = sorted(name for name, layer in classes.items() if layer == 'Diagnostics')
        expected = sorted(name for name, layer in classes.items() if layer != 'Diagnostics')
    else:
        expected = list(names)
    metadata, controls, allowed_skips = {}, None, set()
    if root == ROOT:
        metadata = native_inventory(root)
        controls = policy(root).get('controls')
        if not explicit and any(not metadata[name]['ordinary'] for name in expected):
            raise ValueError('Explicit diagnostics cannot run through ordinary selection')
        if controls:
            allowed_skips = {entry['test'] for entry in controls['quarantine']}
        require_desktop([metadata[name] for name in expected])
    sources = native_sources(root)
    targets = {name: sources.get(name, {}).get('target', 'SpiraTests') for name in expected}
    selected_targets = set(targets.values())
    logical = selected_targets <= {'SpiraCoreTests', 'SpiraSDKContractTests'}
    independent = {frozenset({'SpiraFrontendTests'}): 'Spira Frontend'}
    headless = logical or frozenset(selected_targets) in independent
    scheme = 'Spira Logic' if logical else independent.get(frozenset(selected_targets), 'Spira Native Tests')
    (report / 'selection.json').write_text(json.dumps(dict(all=names is None, classes=expected, excluded=excluded, explicit=explicit,
        tests=[metadata[name] for name in expected] if metadata else [], sourceState=source_state(root) if root==ROOT else None,
        checkReport=(environment or {}).get('SPIRA_CHECK_PARENT_REPORT')), indent=2)+'\n')
    print(f'Native test workspace: {report}', flush=True)
    if controls:
        run_compensations(expected, controls, report, root)
    derived = subprocess.check_output([str(root / 'dev'), 'storage', 'path', 'mac'], cwd=root, text=True).strip()
    if fresh_products:
        if not logical:raise ValueError('Fresh product measurement is limited to the isolated logic targets')
        derived = str(Path(derived)/'GovernanceBaselines'/report.name)
    command = ['xcodebuild', '-project', str(root / 'Spira.xcodeproj'),
               '-scheme', scheme,
               '-configuration', 'Debug', '-destination', 'platform=macOS,arch=arm64',
               '-derivedDataPath', derived]
    selection = []
    if names is None:
        selection += ['-only-testing:' + target for target in sorted(set(targets.values()))]
        selection += ['-skip-testing:SpiraTests/' + name for name in excluded]
    else:
        selection += ['-only-testing:' + targets[name] + '/' + name for name in names]
    spec = dict(report=str(report), root=str(root), command=command, selection=selection,
                timeouts=controls['timeouts'] if controls else dict(compile=1200, execution=600),
                freshProducts=fresh_products, cacheState='fresh-products' if fresh_products else 'existing-products',
                environment=dict(platform='macOS', architecture='arm64'))
    if root == ROOT:
        spec['environment']['toolchain'] = subprocess.check_output(['xcodebuild','-version'],text=True).strip()
    if controls:
        limit = math.ceil(max(controls['laneBudgets'][metadata[name]['lane']]['maxCaseSeconds'] for name in expected))
        spec['testArguments'] = ['-parallel-testing-enabled','NO','-test-timeouts-enabled','YES',
            '-default-test-execution-time-allowance',str(limit),'-maximum-test-execution-time-allowance',str(limit)]
    (report/'worker.json').write_text(json.dumps(spec, indent=2)+'\n')
    command = [str(root/'dev'), 'storage', 'exec', 'mac', '--', sys.executable,
               str(root/'Tools/Development/native_worker.py'), str(report/'worker.json')]
    # Pure targets have no desktop dependency. App/framework fixtures keep the desktop lease.
    session_log = report/'tests.log'
    if not headless:
        session_log = report/'desktop-session.log'
        command = [sys.executable, str(root/'Tools/Development/session_runtime.py'), 'session', '--resource', 'macOS:desktop', '--project', str(root), '--timeout', '1800', '--session-log', str(session_log), '--', *command]
    with (report / 'runner.log').open('w') as log:
        completed = run_owned(command, root, environment or dict(os.environ), log)
    if completed.returncode and not (report/'Tests.xcresult').is_dir():
        raise RuntimeError(f'Native test command failed; see {report / "runner.log"} and {session_log}')
    summary = subprocess.check_output(['xcrun', 'xcresulttool', 'get', 'test-results', 'summary',
                                       '--path', str(report / 'Tests.xcresult')], cwd=root, text=True)
    (report / 'summary.json').write_text(summary)
    result = json.loads(summary)
    tests = subprocess.check_output(['xcrun', 'xcresulttool', 'get', 'test-results', 'tests',
                                     '--path', str(report / 'Tests.xcresult')], cwd=root, text=True)
    (report / 'tests.json').write_text(tests)
    try:
        inventory = validate_inventory(result, json.loads(tests), expected, targets, metadata, controls, allowed_skips)
    except ValueError as error:
        (report / 'inventory.json').write_text(json.dumps(getattr(error, 'inventory',
                                                   {'status': 'failed', 'error': str(error)}), indent=2) + '\n')
        raise
    if completed.returncode:
        inventory.update(status='failed', error='Native command returned nonzero despite parsed results')
    (report / 'inventory.json').write_text(json.dumps(inventory, indent=2) + '\n')
    if completed.returncode:raise RuntimeError(inventory['error'])
    print(f'Native tests: {result["passedTests"]} passed, {result.get("skippedTests", 0)} skipped', flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--layer', choices=LAYERS, action='append', default=[])
    parser.add_argument('--fresh-products', action='store_true', help='Measure fresh and warm compilation of logical targets under the Mac lease')
    parser.add_argument('--logical', action='store_true', help='Run independently compiled Core and SDK contract targets')
    parser.add_argument('--feature', action='append', default=[], help='Project policy feature view')
    parser.add_argument('--target', action='append', default=[], choices=sorted({e['target'] for e in native_sources().values()}),
                        help='Run discovered ordinary classes in an independent compile target')
    parser.add_argument('--class', dest='classes', action='append', default=[])
    parser.add_argument('--all', action='store_true', help='Run the ordinary target, excluding diagnostics')
    parser.add_argument('--list', action='store_true', help='Show selected classes without compilation')
    args = parser.parse_args()
    if args.fresh_products and (not args.logical or args.list):
        parser.error('--fresh-products requires executable --logical selection')
    if args.target:
        args.classes += [name for name, source in native_sources().items()
                         if source['target'] in args.target and source['layer'] != 'Diagnostics']
    if args.logical:
        if args.all or args.layer or args.classes or args.feature or args.target:
            parser.error('--logical requires an independent selection')
        args.classes = [name for name, source in native_sources().items() if source['target'] in {'SpiraCoreTests', 'SpiraSDKContractTests'}]
    if args.all and (args.layer or args.classes or args.feature):
        parser.error('--all cannot be combined with layers/classes')
    requested = args.classes + [name for feature in args.feature for name in feature_classes(feature)]
    names = None if args.all else select(args.layer, requested)
    if args.list:
        print('\n'.join(select(list(LAYERS), []) if names is None else names))
    else:
        run(names, fresh_products=args.fresh_products)


if __name__ == '__main__':
    def interrupted(*_): raise KeyboardInterrupt('Native tests interrupted')
    signal.signal(signal.SIGTERM, interrupted)
    main()
