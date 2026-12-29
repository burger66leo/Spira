#!/usr/bin/env python3
"""Discover test identities and validate their project-owned responsibilities/resources."""
import argparse
import ast
from collections import Counter
import os
import fnmatch
from functools import lru_cache
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[2]
LAYERS = ('Contracts', 'Core', 'Features', 'Integration', 'Presentation')
TEST_CLASS = re.compile(r'\b(?:final\s+)?class\s+(\w+)\s*:\s*XCTestCase\b')
RESOURCE_VALUES = {
    'network': {'none', 'fixture', 'external'}, 'ui': {'none', 'appkit', 'realitykit', 'hardware'},
    'clock': {'injected', 'wall'}, 'stores': {'none', 'temporary', 'external'},
    'processes': {'none', 'owned', 'external'}, 'storage': {'none', 'mac', 'sdk'},
}
# Direct effects in deterministic test source are rejected. Compile isolation additionally
# constrains transitive production dependencies; source scanning alone cannot prove purity.
EFFECTS = {
    'ui': r'\b(?:NSWindow|NSPanel|NSApplication|NSScreen|ARView|NSBitmapImageRep|FeedbackFocusMaskRenderer|ActionSymbolResolver)\b',
    'clock': r'\b(?:Task\.sleep|Thread\.sleep|asyncAfter)\b',
    'stores': r'\b(?:FileManager|UserDefaults|Bundle)\b|Data\s*\(contentsOf:|\bSpiraConfiguration\s*\.\s*demo\b|\bGestureContentCatalog\s*\.\s*definitions\b',
    'network': r'\b(?:URLSession|URLProtocol)\b',
    'processes': r'\bProcess\s*\(|CommandProcessRunner\s*\(',
}


def policy(root=ROOT):
    return json.loads((root / 'devkit-project.json').read_text())['testGovernance']


def native_sources(root=ROOT):
    result = {}
    files = [*sorted((root / 'SpiraTests').rglob('*.swift')),
             *sorted((root / 'Packages/SpiraExtensionKit/Tests/SpiraExtensionKitTests').glob('*.swift'))]
    for path in files:
        relative = path.relative_to(root).as_posix()
        if relative.startswith('SpiraTests/'):
            layer = path.relative_to(root / 'SpiraTests').parts[0]
            if relative.startswith('SpiraTests/Core/Isolated/'):
                target = 'SpiraCoreTests'
            elif relative.startswith(('SpiraTests/Features/Settings/Isolated/', 'SpiraTests/Presentation/Isolated/')):
                target = 'SpiraFrontendTests'
            else:
                target = 'SpiraTests'
        else:
            layer, target = 'Contracts', 'SpiraSDKContractTests'
        if layer not in (*LAYERS, 'Diagnostics'):
            raise ValueError(f'Unclassified native test source: {relative}')
        text = path.read_text()
        classes = list(TEST_CLASS.finditer(text))
        for index, match in enumerate(classes):
            name = match[1]
            if name in result:
                raise ValueError(f'Duplicate test class: {name}')
            body = text[match.end():classes[index + 1].start() if index + 1 < len(classes) else len(text)]
            # Project XCTest convention: concrete classes with zero-argument test methods.
            methods = sorted(set(re.findall(r'\bfunc\s+(test\w+)\s*\(\s*\)', body)))
            result[name] = dict(path=relative, layer=layer, target=target,
                                methods=[name + '/' + method + '()' for method in methods])
    return result


def validate_resources(resources, lane):
    if set(resources) != RESOURCE_VALUES.keys() or any(
            value not in RESOURCE_VALUES[key] for key, value in resources.items()):
        raise ValueError(f'Invalid resource declaration: {resources}')
    if lane == 'deterministic' and any(resources[key] != 'none' for key in ('network', 'ui', 'stores', 'processes')):
        raise ValueError('Deterministic tests cannot declare effects')
    if lane == 'deterministic' and resources['clock'] != 'injected':
        raise ValueError('Deterministic tests must inject time')
    if lane not in ('deterministic', 'local', 'desktop', 'explicit', 'candidate'):
        raise ValueError(f'Unknown execution lane: {lane}')
    if (resources['network'] == 'external' or resources['ui'] == 'hardware'
            or resources['stores'] == 'external' or resources['processes'] == 'external') and lane not in ('explicit', 'candidate'):
        raise ValueError('External effects must be explicit')
    if resources['ui'] in ('appkit', 'realitykit') and lane not in ('desktop', 'explicit', 'candidate'):
        raise ValueError('Framework lifecycle requires a desktop lane')


def inventory(root=ROOT, configuration=None):
    spec = configuration if configuration is not None else policy(root)
    entries, matched = [], Counter()
    sources = native_sources(root)
    for name, source in sources.items():
        matches = [(i, rule) for i, rule in enumerate(spec['native'])
                   if any(fnmatch.fnmatchcase(source['path'], p) for p in rule['paths'])]
        if len(matches) != 1:
            raise ValueError(f'Expected one test owner/resource rule: {source["path"]}')
        index, rule = matches[0]
        matched[index] += 1
        profile = spec['profiles'][rule['profile']]
        validate_resources(profile['resources'], profile['lane'])
        if rule['owner'] not in spec['modules']:
            raise ValueError(f'Unknown module owner: {rule["owner"]}')
        if set(rule.get('covers', [])) - set(spec['modules']):
            raise ValueError('Unknown collaboration module')
        explicit = profile['lane'] in ('explicit', 'candidate')
        if (source['layer'] == 'Diagnostics') != explicit:
            raise ValueError(f'Diagnostic placement disagrees with execution lane: {name}')
        text = (root / source['path']).read_text()
        if profile['lane'] == 'deterministic':
            for resource, pattern in EFFECTS.items():
                if re.search(pattern, text):
                    raise ValueError(f'Undeclared {resource} effect in deterministic test: {name}')
        entries.append(dict(id=name, runner='native', **source, owner=rule['owner'],
                            lane=profile['lane'], resources=profile['resources'], ordinary=not explicit,
                            covers=sorted(set([rule['owner'], *rule.get('covers', [])]))))
    for i, rule in enumerate(spec['native']):
        if not matched[i]:
            raise ValueError(f'Stale native metadata: {rule["paths"]}')
        for pattern in rule['paths']:
            if not any(fnmatch.fnmatchcase(s['path'], pattern) for s in sources.values()):
                raise ValueError(f'Stale native path: {pattern}')
    # Other runners own suite/file identities. Test methods remain runner-discovered.
    seen_paths = set()
    for rule in spec['suites']:
        files = sorted({p for pattern in rule['paths'] for p in root.glob(pattern) if p.is_file()})
        if not files:
            raise ValueError(f'Stale suite metadata: {rule["paths"]}')
        profile = spec['profiles'][rule['profile']]
        validate_resources(profile['resources'], profile['lane'])
        if rule['owner'] not in spec['modules'] or not rule.get('layer'):
            raise ValueError('Suite requires a known owner and responsibility')
        for path in files:
            relative = path.relative_to(root).as_posix()
            if relative in seen_paths:
                raise ValueError(f'Duplicate suite path: {relative}')
            seen_paths.add(relative)
            if path.suffix == '.py':
                tree = ast.parse(path.read_text())
                if not any(isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef)) and n.name.startswith('test') for n in ast.walk(tree)):
                    raise ValueError(f'Empty test suite: {relative}')
            entries.append(dict(id=relative, path=relative, runner=rule['runner'], layer=rule['layer'],
                                owner=rule['owner'], lane=profile['lane'], resources=profile['resources'],
                                ordinary=profile['lane'] not in ('explicit', 'candidate')))
    discovered = set()
    for base in ('Packages', 'Tools', 'Extensions'):
        for folder, dirs, files in os.walk(root/base):
            dirs[:] = [d for d in dirs if d not in ('.build', 'node_modules', '.swiftpm', '__pycache__')]
            for name in files:
                if any(fnmatch.fnmatchcase(name, p) for p in ('test_*.py', '*Tests.swift', '*.test.ts')):
                    discovered.add((Path(folder)/name).relative_to(root).as_posix())
    # Shell entrypoints are not Python test suites.
    nonnative = discovered - {s['path'] for s in sources.values()}
    if nonnative != seen_paths:
        raise ValueError(f'Suite ownership mismatch: missing={sorted(nonnative-seen_paths)}, stale={sorted(seen_paths-nonnative)}')
    manifest = json.loads((root / 'devkit-project.json').read_text())
    for operation, metadata in spec['diagnostics'].items():
        if operation not in manifest['operations'] or metadata['owner'] not in spec['modules']:
            raise ValueError(f'Unknown diagnostic operation/owner: {operation}')
        profile = spec['profiles'][metadata['profile']]
        validate_resources(profile['resources'], profile['lane'])
        if profile['lane'] not in ('explicit', 'candidate'):
            raise ValueError('Diagnostic operation must be explicit')
        entries.append(dict(id=operation, runner='diagnostic', layer='Diagnostics', owner=metadata['owner'],
                            lane=profile['lane'], resources=profile['resources'], ordinary=False))
    declared = {name for name in manifest['operations'] if name.startswith('check.diagnostic-')}
    if declared != set(spec['diagnostics']):
        raise ValueError('Every diagnostic operation needs resource/owner metadata')
    if 'dependencies' in spec:
        if set(spec['dependencies']) != set(spec['modules']) or any(
                set(inputs) - set(spec['modules']) for inputs in spec['dependencies'].values()):
            raise ValueError('Unknown module dependency owner')
        for route in spec['moduleRoutes']:
            if not route.get('paths') or (not route.get('fallback') and
                    (not route.get('owners') or set(route['owners']) - set(spec['modules']))):
                raise ValueError('Invalid module impact route')
        for name, patterns in spec['features'].items():
            if not patterns or any(not any(e['runner'] == 'native' and e['ordinary'] and
                    fnmatch.fnmatchcase(e['path'], pattern) for e in entries) for pattern in patterns):
                raise ValueError(f'Stale feature selection: {name}')
    for operation, owner in spec.get('operationOwners', {}).items():
        if owner not in spec['modules'] or operation not in {*manifest['operations'], *manifest['validation']['nodes']}:
            raise ValueError(f'Stale/unknown operation owner: {operation}')
    if 'controls' in spec:
        from governance_controls import validate_controls
        validate_controls(spec['controls'], entries, manifest['operations'], root=root)
    return sorted(entries, key=lambda e: (e['runner'], e['id']))


@lru_cache(maxsize=4)
def _native_inventory(root, fingerprint):
    return {entry['id']: entry for entry in inventory(root) if entry['runner'] == 'native'}


def native_inventory(root=ROOT):
    inputs = [root/'devkit-project.json', *sorted((root/'SpiraTests').rglob('*.swift')),
              *sorted((root/'Packages/SpiraExtensionKit/Tests/SpiraExtensionKitTests').glob('*.swift'))]
    fingerprint = tuple((str(p), p.stat().st_mtime_ns, p.stat().st_size) for p in inputs)
    return _native_inventory(root, fingerprint)


def feature_classes(name, root=ROOT):
    spec = policy(root)
    if name not in spec['features']:
        raise ValueError(f'Unknown test feature: {name}')
    entries = native_inventory(root)
    selected = set()
    for pattern in spec['features'][name]:
        matches = {e['id'] for e in entries.values() if e['ordinary'] and fnmatch.fnmatchcase(e['path'], pattern)}
        if not matches:
            raise ValueError(f'Stale/explicit feature selection: {pattern}')
        selected.update(matches)
    if not selected:
        raise ValueError(f'Empty test feature: {name}')
    return sorted(selected)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--json', action='store_true')
    args = parser.parse_args()
    entries = inventory()
    if args.json:
        print(json.dumps(entries, indent=2))
    else:
        print(f'Test governance: {len(entries)} owned test/diagnostic identities; resources validated.')


if __name__ == '__main__':
    main()
