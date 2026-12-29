#!/usr/bin/env python3
"""Validate a clean author-only export, CLI, external consumer and public API baseline."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
import uuid

from export_sdk import ROOT, export

MODULES = {'SpiraExtensionKit', 'SpiraExtensionIO'}


def run(args, cwd=ROOT):
    return subprocess.run([str(value) for value in args], cwd=cwd, check=True)


def api_surface(graphs):
    symbols = {}
    relationships = set()
    for path in graphs.glob('*.json'):
        graph = json.loads(path.read_text())
        if graph.get('module', {}).get('name') not in MODULES:
            continue
        for symbol in graph['symbols']:
            if symbol['accessLevel'] not in ('public', 'open'):
                continue
            symbols[symbol['identifier']['precise']] = {
                'kind': symbol['kind']['identifier'],
                'declaration': ''.join(part['spelling'] for part in symbol['declarationFragments']),
            }
        for item in graph.get('relationships', []):
            if item['kind'] in ('conformsTo', 'memberOf'):
                relationships.add((item['kind'], item['source'], item['target']))
    if not symbols:
        raise ValueError('No public symbols extracted')
    return {'symbols': dict(sorted(symbols.items())), 'relationships': sorted(relationships)}


def check_api(baseline, current):
    errors = [name for name, value in baseline['symbols'].items() if current['symbols'].get(name) != value]
    relationships = {tuple(item) for item in current['relationships']}
    errors += ['relationship: ' + str(item) for item in baseline['relationships'] if tuple(item) not in relationships]
    old_enums = {key for key, value in baseline['symbols'].items() if value['kind'] == 'swift.enum'}
    for kind, source, target in relationships:
        if kind == 'memberOf' and target in old_enums and source not in baseline['symbols'] and current['symbols'].get(source, {}).get('kind') == 'swift.enum.case':
            errors.append('new exhaustive enum case: ' + source)
    if errors:
        raise ValueError('Public 1.x API break:\n' + '\n'.join(errors))


MATRIX_START = '<!-- capability-matrix:start -->'
MATRIX_END = '<!-- capability-matrix:end -->'

def capability_matrix(discovery):
    lines = ['| Operation | Edge stage | Edge continuous | Edge shuttle | Dial | Requirement | Completion |',
             '| --- | --- | --- | --- | --- | --- | --- |']
    for item in discovery['capabilities']:
        surfaces = item['eligibleSurfaces']
        flags = ['Yes' if name in surfaces else '—' for name in ['edgeStage', 'edgeContinuous', 'edgeShuttle', 'dial']]
        requirement = item['setupRequirement']
        if item.get('requiredForegroundBundleIdentifier'):
            requirement += '; Shuttle only: `' + item['requiredForegroundBundleIdentifier'] + '` foreground'
        lines.append('| `' + item['type'] + '` | ' + ' | '.join(flags) + ' | ' + requirement + ' | ' + item['completionSemantics'] + ' |')
    return '\n'.join(lines)


def compile_export(report, scratch, update_api):
    destination = export(report / 'SDK')
    forbidden = ['Sources/SpiraHostClient', 'Sources/SpiraExtensionKit/ConfigurationControl.swift', 'Sources/SpiraCLI/ConfigCommands.swift', 'Spira']
    if any((destination / path).exists() for path in forbidden):
        raise ValueError('Native/control source leaked into public export')
    # Everything below runs against the exported tree, without sibling native fixtures.
    run(['swift', 'test', '--package-path', destination, '--scratch-path', scratch])
    binary = Path(subprocess.check_output(['swift', 'build', '--package-path', str(destination), '--scratch-path', str(scratch), '--show-bin-path'], text=True).strip())
    cli = binary / 'spira'
    version = json.loads(subprocess.check_output([cli, 'version', '--json'], cwd=report, text=True))
    discovery = json.loads(subprocess.check_output([cli, 'capabilities', '--json'], cwd=report, text=True))
    if version['buildFlavor'] != 'author-source' or version['sdkReleaseStatus'] != 'unpublished':
        raise ValueError('Public CLI version must identify the unpublished author source')
    if discovery['cliProtocolVersion'] != 3 or any(discovery['appIntegration'].values()):
        raise ValueError('Public author discovery unexpectedly exposes App control')
    if any(item['name'].split('.')[0] in {'config', 'gesture', 'raycast'} for item in discovery['commands']):
        raise ValueError('Internal commands leaked into public discovery')
    readme = (destination / 'README.md').read_text()
    matrix = readme.split(MATRIX_START, 1)[1].split(MATRIX_END, 1)[0].strip()
    if matrix != capability_matrix(discovery):
        raise ValueError('SDK capability matrix differs from author discovery')
    # Exercise the author workflow entirely inside the clean export.
    for starter in ['window-halves', 'window-dial', 'volume', 'resolve-shuttle']:
        workspace = report / ('init-' + starter)
        scope = ['--app-bundle-id', 'com.blackmagic-design.DaVinciResolve'] if starter == 'resolve-shuttle' else ['--universal']
        run([cli, 'extension', 'init', workspace, '--starter', starter, '--name', 'Author ' + starter,
             '--id', 'org.example.init-' + starter, '--author', 'Example', '--license', 'MIT', *scope, *(['--with-configuration'] if starter == 'window-halves' else []), '--non-interactive'])
        run([cli, 'extension', 'validate', workspace, '--json'])
        packed_starter = report / ('init-' + starter + '.json')
        run([cli, 'extension', 'pack', workspace, '--output', packed_starter, '--json'])
        run([cli, 'extension', 'validate', packed_starter, '--json'])
        payload = json.loads(packed_starter.read_text())
        source_files = [workspace / 'manifest.json', *[workspace / path for path in payload['manifest']['gestures']], packed_starter]
        original_bytes = {path: path.read_bytes() for path in source_files}
        for output in source_files:
            source = packed_starter if output == packed_starter else workspace
            rejected = subprocess.run([cli, 'extension', 'pack', source, '--output', output, '--json'],
                                      cwd=report, capture_output=True, text=True)
            failure = json.loads(rejected.stdout)
            if rejected.returncode != 2 or failure['diagnostics'][0]['code'] != 'cli.output_overlaps_source':
                raise ValueError('Clean SDK accepted an output that overlaps author input')
            if original_bytes != {path: path.read_bytes() for path in source_files}:
                raise ValueError('Rejected clean SDK pack changed source bytes')
        run([cli, 'extension', 'validate', workspace, '--json'])
        def physical_fields(value):
            if isinstance(value, dict):
                return bool(set(value) & {'threshold', 'fullRangeDistance', 'defaults', 'tuning', 'neutralDistance', 'armingSeconds', 'freezePointer', 'hapticEnabled'}) or any(physical_fields(x) for x in value.values())
            return isinstance(value, list) and any(physical_fields(x) for x in value)
        if physical_fields(payload) or payload['manifest']['formatVersion'] != 17 or payload['manifest']['apiVersion'] != 17:
            raise ValueError('Author scaffold leaked native input or an old format: ' + starter)
        if starter == 'window-dial' and (payload['gestures'][0]['type'] != 'dial' or payload['manifest'].get('configurations')):
            raise ValueError('Standalone Dial acquired another authoring concept')
    dial_workspace = report / 'dial-workspace'
    run([cli, 'extension', 'init', dial_workspace, '--starter', 'window-dial', '--name', 'Author Dial', '--id', 'org.example.author-dial', '--author', 'Example', '--license', 'MIT', '--universal', '--non-interactive'])
    dial_manifest = json.loads((dial_workspace / 'manifest.json').read_text())
    if dial_manifest.get('configurations'):
        raise ValueError('Standalone Dial acquired an unnecessary configuration wrapper')
    if dial_manifest['operations'] != json.loads((destination / 'Examples/WindowDial/manifest.json').read_text())['operations']:
        raise ValueError('Dial starter/example execution content differs')
    icons = json.loads((destination / 'Examples/CustomIcons/manifest.json').read_text())
    icon = next(item['icon'] for item in icons['operations'] if isinstance(item.get('icon'), dict))
    image = report / 'author.svg'; image.write_text(icon['source'])
    run([cli, 'extension', 'set-icon', dial_workspace, '--target', 'gesture:window-dial', '--file', image])
    run([cli, 'extension', 'set-icon', dial_workspace, '--target', 'package', '--symbol', 'macwindow'])
    for options in (['--file', image, '--rendering', 'template'], ['--file', image, '--symbol', 'star']):
        if subprocess.run([cli, 'extension', 'set-icon', dial_workspace, '--target', 'package', *options], capture_output=True).returncode == 0:
            raise ValueError('Removed or conflicting icon options accepted')
    for name in ['format-15-prepublic.json', 'format-16-prepublic.json', 'format-16-package-unit-prepublic.json']:
        old = destination / 'Tests/PublicAuthorSDKTests/Fixtures' / name
        if subprocess.run([cli, 'extension', 'validate', old, '--json'], capture_output=True).returncode == 0:
            raise ValueError('Frozen input unexpectedly accepted: ' + name)
    run([cli, 'extension', 'validate', dial_workspace, '--json'])
    run([cli, 'extension', 'pack', dial_workspace, '--output', report / 'author-dial.json', '--json'])
    run([cli, 'extension', 'validate', report / 'author-dial.json', '--json'])
    golden = destination / 'Tests/PublicAuthorSDKTests/Fixtures/Current.json'
    canonical = destination / 'Tests/PublicAuthorSDKTests/Fixtures/PackageUnit/package.json'
    run([cli, 'extension', 'validate', golden, '--json'])
    run([cli, 'extension', 'validate', canonical, '--json'])
    calendar = destination / 'Tests/PublicAuthorSDKTests/Fixtures/CalDays/caldays.json'
    if subprocess.run([cli, 'extension', 'validate', calendar, '--json'], cwd=report, capture_output=True).returncode == 0:
        raise ValueError('Retired Calendar package unexpectedly accepted')
    raycast = destination / 'Examples/RaycastFileSearch'
    run([cli, 'extension', 'validate', raycast, '--json'])
    run([cli, 'extension', 'pack', raycast, '--output', report / 'raycast.json', '--json'])
    run([cli, 'extension', 'validate', report / 'raycast.json', '--json'])
    affinity = destination / 'Examples/AffinityDial'
    run([cli, 'extension', 'validate', affinity, '--json'])
    run([cli, 'extension', 'pack', affinity, '--output', report / 'affinity.json', '--json'])
    run([cli, 'extension', 'validate', report / 'affinity.json', '--json'])
    finder = destination / 'Examples/FinderDial'
    run([cli, 'extension', 'validate', finder, '--json'])
    run([cli, 'extension', 'pack', finder, '--output', report / 'finder.json', '--json'])
    run([cli, 'extension', 'validate', report / 'finder.json', '--json'])
    simple = destination / 'Examples/WindowHalves'
    run([cli, 'extension', 'validate', simple, '--json'])
    window_halves = report / 'window-halves.json'
    run([cli, 'extension', 'pack', simple, '--output', window_halves, '--json'])
    run([cli, 'extension', 'validate', window_halves, '--json'])
    volume = destination / 'Examples/Volume'
    run([cli, 'extension', 'validate', volume, '--json'])
    shuttle = destination / 'Examples/ResolveShuttle'
    run([cli, 'extension', 'validate', shuttle, '--json'])
    current_calendar = destination / 'Examples/CalDays'
    run([cli, 'extension', 'validate', current_calendar, '--json'])
    schemas = json.loads(subprocess.check_output([cli, 'extension', 'schema', '--json'], cwd=report, text=True))
    if 'extension-manifest.schema.json' not in schemas['schemas']:
        raise ValueError('CLI schemas are not self-contained')
    rejected = subprocess.run([cli, 'config', 'read', '--json'], cwd=report, capture_output=True, text=True)
    if rejected.returncode != 2:
        raise ValueError('Public CLI unexpectedly accepted host control')
    scaffold = report / 'authored'
    packed = report / 'authored.json'
    run([cli, 'extension', 'init', scaffold, '--starter', 'window-halves', '--name', 'Reversed Window Halves',
         '--id', 'org.example.author-test', '--author', 'Example', '--license', 'MIT', '--universal', '--non-interactive'])
    gesture_file = scaffold / 'window-halves.json'
    gesture = json.loads(gesture_file.read_text())
    stage = gesture['definition']['interaction']['stages'][0]
    original_stage = json.loads((simple / 'window-halves.json').read_text())['definition']['interaction']['stages'][0]
    if stage != original_stage or stage != {'negativeActionID': 'left', 'positiveActionID': 'right'}:
        raise ValueError('Window Halves starter and example must match the quickstart')
    stage.update(negativeActionID='right', positiveActionID='left')
    gesture_file.write_text(json.dumps(gesture, indent=2) + '\n')
    run([cli, 'extension', 'validate', scaffold, '--json'])
    run([cli, 'extension', 'pack', scaffold, '--output', packed, '--json'])
    run([cli, 'extension', 'validate', packed, '--json'])
    authored = json.loads(packed.read_text())
    if 'configurations' in authored['manifest']:
        raise ValueError('Simple scaffold unexpectedly requires App composition')
    if authored['gestures'][0]['definition']['interaction']['stages'][0] != stage:
        raise ValueError('Packed Window Halves lost the authored stage')
    run(['swift', 'run', '--package-path', destination / 'Examples/SwiftConsumer', '--scratch-path', str(scratch) + '-consumer', 'Consumer', simple], cwd=report)
    run(['swift', 'run', '--package-path', destination / 'Examples/SwiftConsumer', '--scratch-path', str(scratch) + '-consumer', 'Consumer', volume], cwd=report)
    run(['swift', 'run', '--package-path', destination / 'Examples/SwiftConsumer', '--scratch-path', str(scratch) + '-consumer', 'Consumer', shuttle], cwd=report)
    run(['swift', 'run', '--package-path', destination / 'Examples/SwiftConsumer', '--scratch-path', str(scratch) + '-consumer', 'Consumer', current_calendar], cwd=report)
    run(['swift', 'run', '--package-path', destination / 'Examples/SwiftConsumer', '--scratch-path', str(scratch) + '-consumer', 'Consumer', packed], cwd=report)
    run(['swift', 'run', '--package-path', destination / 'Examples/SwiftConsumer', '--scratch-path', str(scratch) + '-consumer', 'Consumer', golden], cwd=report)
    run(['swift', 'run', '--package-path', destination / 'Examples/SwiftConsumer', '--scratch-path', str(scratch) + '-consumer', 'Consumer', canonical], cwd=report)
    run(['swift', 'run', '--package-path', destination / 'Examples/SwiftConsumer', '--scratch-path', str(scratch) + '-consumer', 'Consumer', destination / 'Examples/CustomIcons'], cwd=report)
    graphs = report / 'symbols'
    graphs.mkdir()
    sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
    for module in sorted(MODULES):
        run(['swift', 'symbolgraph-extract', '-module-name', module, '-I', binary, '-I', binary / 'Modules',
             '-sdk', sdk, '-target', 'arm64-apple-macosx26.0', '-output-dir', graphs, '-minimum-access-level', 'public'])
    surface = api_surface(graphs)
    baseline = ROOT / 'Packages/SpiraExtensionKit/API/1.0.json'
    if update_api:
        baseline.parent.mkdir(parents=True, exist_ok=True)
        baseline.write_text(json.dumps(surface, sort_keys=True, indent=2) + '\n')
    else:
        check_api(json.loads(baseline.read_text()), surface)
    (report / 'api.json').write_text(json.dumps(surface, sort_keys=True, indent=2) + '\n')
    print(f'Public SDK export, CLI, source consumer and {len(surface["symbols"])} API symbols passed: {report}', flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--update-api', action='store_true', help='Explicitly establish/review the source API baseline; never used by ordinary checks')
    parser.add_argument('--locked-report', type=Path)
    parser.add_argument('--scratch', type=Path)
    args = parser.parse_args()
    if args.locked_report:
        compile_export(args.locked_report, args.scratch, args.update_api)
        return
    report = ROOT / '.build/sdk-public-runs' / str(uuid.uuid4())
    report.mkdir(parents=True)
    scratch = subprocess.check_output([ROOT / 'dev', 'storage', 'path', 'sdk'], text=True).strip()
    command = [ROOT / 'dev', 'storage', 'exec', 'sdk', '--', sys.executable, Path(__file__),
               '--locked-report', report, '--scratch', Path(scratch) / 'public-author-sdk']
    if args.update_api:
        command.append('--update-api')
    run(command)


if __name__ == '__main__':
    main()
