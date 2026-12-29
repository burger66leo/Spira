#!/usr/bin/env python3
"""Spira's Mac compiler, invoked only inside the mac storage guard."""
import argparse
import json
import os
from pathlib import Path
from compiler_runtime import load_compiler

ROOT = Path(__file__).resolve().parents[2]
def build(derived):
    request_file = os.environ.get('APPLE_RUNNER_BUILD_REQUEST')
    request = json.loads(Path(request_file).read_text()) if request_file else None
    configuration = 'Debug'
    if request:
        if (request.get('schemaVersion') != 1 or request.get('project') != str(ROOT / 'Spira.xcodeproj')
                or request.get('scheme') != 'Spira' or request.get('configuration') not in ('Debug', 'Release')
                or request.get('destination', {}).get('platform') != 'macOS'
                or request['destination'].get('variant') or not request.get('token')):
            raise RuntimeError('Unsupported Runner build request')
        configuration = request['configuration']
        artifact = Path(request['artifactDirectory'])
        if not artifact.is_absolute() or not artifact.is_dir() or artifact.is_symlink():
            raise RuntimeError('Runner artifact directory must already exist')
    base = ['xcodebuild', '-project', str(ROOT / 'Spira.xcodeproj'), '-scheme', 'Spira',
            '-configuration', configuration, '-destination', 'platform=macOS,arch=arm64',
            '-derivedDataPath', derived]
    if request and request.get('allowProvisioningUpdates'):
        base.append('-allowProvisioningUpdates')
    compiler = load_compiler()
    if request:
        if request.get('targetName') not in (None, 'Spira'):
            raise RuntimeError('Unsupported Runner build target')
        # Keep owner-build v1 wire fields and the product-owned Mac recipe.
        request['destination'].setdefault('spec', 'platform=macOS,arch=arm64')
        request['targetName'] = 'Spira'
        normalized = artifact/'compiler-request.json'
        normalized.write_text(json.dumps(request)+'\n')
        compiler.owner_build(normalized, base)
    else:
        compiler.run([*base, 'build'], cwd=ROOT)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--derived-data', required=True)
    build(parser.parse_args().derived_data)
