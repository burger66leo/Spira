#!/usr/bin/env python3
"""Spira Preview recipe over shared compiler freshness and toolchain identity."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/'Development'))
from compiler_runtime import load_compiler

ROOT = Path(__file__).resolve().parents[2]
RECEIPT = 'Contents/preview-build.json'
SDK_FILES = [name+'.swiftmodule' for name in ('SpiraExtensionKit', 'SpiraExtensionIO')]
SDK_FILES += ['libSpiraExtensionKit.dylib', 'libSpiraExtensionIO.dylib']


def input_patterns(root, recipe):
    manifest = json.loads((root/'ui-visual.json').read_text())
    if 'buildInputs' not in manifest:
        return manifest['sourceInputs']  # Existing receipt fixtures / old declarations.
    if recipe not in {'settings', 'edge', 'ring', 'sdk'}:
        raise ValueError('Unknown Preview build recipe')
    recipes = manifest['buildInputs']
    return recipes[recipe] + ([] if recipe == 'sdk' else recipes['shared'])


def input_state(root, toolchain, recipe=None):
    return load_compiler().input_state(root, input_patterns(root, recipe), toolchain, recipe=recipe)


def sources(root, recipe):
    # The same declared files drive compilation and reuse. SDK modules compile separately.
    return [path for path in load_compiler().resolve_inputs(root,input_patterns(root,recipe))
            if path.suffix=='.swift' and path.relative_to(root).parts[0] in {'Spira','Tools'}]


def compiler_identity():
    return load_compiler().toolchain_identity()


def update(root, app, action, toolchain, recipe=None):
    cache = Path(os.environ.get('SPIRA_PREVIEW_CACHE', root/'.build/preview-cache'))
    recipe = recipe or {'SpiraSettingsPreview': 'settings', 'SpiraEdgePreview': 'edge',
                        'SpiraRingPreview': 'ring'}.get(app.stem)
    sdk = recipe == 'sdk'
    if sdk and action != 'prepare' and not (app/'libSpiraExtensionIO.dylib').is_file():
        raise ValueError('Preview SDK IO library missing; build explicitly first')
    load_compiler().freshness(root, app, action, input_state(root, toolchain, recipe),
        executable=app/'libSpiraExtensionKit.dylib' if sdk else app/'Contents/MacOS'/app.stem,
        extra_outputs=[] if sdk else [cache/'sdk'/name for name in SDK_FILES],
        output_files=SDK_FILES if sdk else None, receipt='.compile-receipt.json' if sdk else RECEIPT)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['prepare', 'record', 'verify', 'sources'])
    parser.add_argument('app', type=Path, nargs='?')
    parser.add_argument('--recipe', choices=['settings', 'edge', 'ring', 'sdk'])
    args = parser.parse_args()
    try:
        if args.action == 'sources':
            if not args.recipe or args.recipe=='sdk':
                raise ValueError('sources requires a Preview recipe')
            print('\n'.join(str(path.relative_to(ROOT)) for path in sources(ROOT,args.recipe)))
        else:
            if args.app is None:
                raise ValueError('Receipt operation requires a product path')
            update(ROOT, args.app.resolve(), args.action, compiler_identity(), args.recipe)
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        print('preview: '+str(error), file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
