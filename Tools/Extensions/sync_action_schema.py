#!/usr/bin/env python3
"""Regenerate/check the portable Action schema from the SDK registry via its thin CLI."""
import argparse
import json
from pathlib import Path
import subprocess
import sys

from verify_public_sdk import capability_matrix, MATRIX_START, MATRIX_END

ROOT = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--check', action='store_true')
parser.add_argument('--cli', type=Path, default=ROOT / 'Tools/Extensions/spira')
args = parser.parse_args()
result = subprocess.run([str(args.cli), 'capabilities', '--json'], check=False, capture_output=True, text=True)
if result.returncode:
    sys.stderr.write(result.stderr or result.stdout)
    raise SystemExit(result.returncode)
catalog = json.loads(result.stdout)
parameters = catalog
capabilities = catalog['capabilities']
path = ROOT / 'Schemas/extension-gesture.schema.json'
schema = json.loads(path.read_text())
variants = [item['configurationSchema'] for item in capabilities]
for item in capabilities:
    if item['supportsLocalSetupSlot']:
        variants.append({'type': 'object', 'properties': {'type': {'const': item['type']}, 'needsLocalSetup': {'const': True}}, 'required': ['type', 'needsLocalSetup'], 'additionalProperties': False})
schema['$defs']['action']['properties']['configuration'] = {'oneOf': variants}
schema['$defs']['valueMapping'] = parameters['valueMappingSchema']
schema['$defs']['valueMappingPolicy'] = parameters['valueMappingPolicySchema']
schema['$defs']['valueMappingPresets'] = parameters['valueMappingPresetsSchema']
for interaction in schema['allOf'][0]['then']['properties']['definition']['properties']['interaction']['oneOf']:
    properties = interaction.get('properties', {})
    if properties.get('mode', {}).get('const') == 'continuous':
        control = properties['control']
        control['properties']['valueMappingPresets'] = {'$ref': '#/$defs/valueMappingPresets'}
        control['dependentRequired']['valueMappingPresets'] = ['valueMapping']
outputs = {path: schema}
manifest_path = ROOT / 'Schemas/extension-manifest.schema.json'
manifest = json.loads(manifest_path.read_text())
versions = catalog['packageVersions']
for field in ['formatVersion', 'apiVersion']:
    manifest['properties'][field] = {'type': 'integer', 'enum': versions}
# Version-specific content shape is maintained alongside the SDK manifest decoder.
outputs[manifest_path] = manifest
package_path = ROOT / 'Schemas/extension-package.schema.json'
package = json.loads(package_path.read_text())
# Packed packages enforce the corresponding recipe representation per version.
outputs[package_path] = package
for output_path, document in outputs.items():
    if args.check:
        if json.loads(output_path.read_text()) != document:
            raise SystemExit(f'{output_path.name} differs from SDK registry; run Tools/Extensions/sync_action_schema.py.')
    else:
        output_path.write_text(json.dumps(document, ensure_ascii=False, indent=2) + '\n')
print('Action schemas match SDK registry.' if args.check else 'Updated portable Action schemas from SDK registry.')

readme_path = ROOT / 'Packages/SpiraExtensionKit/README.md'
readme = readme_path.read_text()
prefix, content = readme.split(MATRIX_START, 1)
_, suffix = content.split(MATRIX_END, 1)
updated = prefix + MATRIX_START + '\n' + capability_matrix(catalog) + '\n' + MATRIX_END + suffix
if args.check:
    if updated != readme:
        raise SystemExit('SDK capability matrix differs; run Tools/Extensions/sync_action_schema.py.')
else:
    readme_path.write_text(updated)
