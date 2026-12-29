#!/usr/bin/env python3
"""Map SettingsPreview sources to persistent Swift driver outputs."""
import hashlib
import json
from pathlib import Path
import shutil
import sys

from build_receipt import ROOT, SDK_FILES, compiler_identity, input_patterns, load_compiler, sources


def output_file_map(app):
    compiler = load_compiler()
    swift_sources = sources(ROOT, 'settings')
    inputs = compiler.resolve_inputs(ROOT, input_patterns(ROOT, 'settings'))
    sdk = app.parent.parent / 'sdk'
    compile_inputs = [path for path in inputs if path.suffix == '.h']
    compile_inputs += [sdk / name for name in SDK_FILES]
    compile_inputs += [Path(__file__), Path(__file__).with_name('run.sh')]
    # Swift tracks source edits. Invalidate external dependencies explicitly;
    # resource changes only need a new bundle.
    identity = dict(
        toolchain=compiler_identity(),
        files=[str(path.relative_to(ROOT)) for path in swift_sources],
        dependencies=compiler.digest_files(ROOT, compile_inputs),
    )
    directory = app.parent / 'settings-incremental'
    stamp = directory / 'identity.json'
    state = json.dumps(identity, sort_keys=True)
    if not stamp.is_file() or stamp.read_text() != state:
        if directory.exists():
            shutil.rmtree(directory)
        directory.mkdir(parents=True)
        stamp.write_text(state)
    outputs = {'': {'swift-dependencies': str(directory / 'module.swiftdeps')}}
    for relative in identity['files']:
        stem = directory / hashlib.sha256(relative.encode()).hexdigest()
        outputs[relative] = {'object': str(stem.with_suffix('.o')),
                             'swift-dependencies': str(stem.with_suffix('.swiftdeps'))}
    path = directory / 'outputs.json'
    data = json.dumps(outputs, indent=2) + '\n'
    if not path.is_file() or path.read_text() != data:
        path.write_text(data)
    return path


if __name__ == '__main__':
    print(output_file_map(Path(sys.argv[1])))
