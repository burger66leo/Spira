"""Compile native interaction and injected action-session rules without live host services."""
import argparse
from pathlib import Path
import re
import sys
from compiler_runtime import load_compiler

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "SettingsPreview"))
from validate_architecture import code

ROOT = Path(__file__).resolve().parents[2]
CORE_FOLDERS = ('Domain/Gestures', 'Domain/Actions', 'Domain/Profiles', 'Gesture', 'Interaction')
CORE_FILES = ('Domain/Input/TouchFrame.swift', 'Domain/Input/GestureCancellationReason.swift',
              'Domain/Input/InteractionInputPolicy.swift', 'Domain/Input/TrackpadObservationSnapshot.swift',
              'Domain/Support/BuiltInName.swift', 'Domain/Support/NativeWireValidation.swift',
              'Domain/Support/ContentAppearanceState.swift',
              'Actions/ContinuousActionSession.swift', 'Actions/ShuttleActionSession.swift',
              'Actions/ExecutionPolicy.swift', 'Domain/Startup/TouchInputReadiness.swift',
              'Domain/Support/SpiraInstancePolicy.swift', 'Domain/Input/ThreeFingerDragRelease.swift',
              'Domain/Startup/RuntimeLaunchPolicy.swift')


def swift_imports(path):
    """Include attributed and declaration-scoped imports in the module boundary."""
    pattern = (r'^[ \t]*(?:@\w+(?:\([^\n)]*\))?[ \t]+)*import[ \t]+'
               r'(?:(?:typealias|struct|class|enum|protocol|let|var|func)[ \t]+)?(\w+)')
    return re.findall(pattern, path.read_text(), re.M)


def live_io(path):
    # Foundation supplies IO and schedulers too; an import allowlist alone is insufficient.
    return re.search(r'\b(?:Bundle|FileManager|UserDefaults|ProcessInfo|Process|URLSession|URLProtocol|Timer|Thread|DispatchQueue)\b'
                     r'|\b(?:Data|String)\s*\(contentsOf:|\bTask\s*\.\s*sleep\b', code(path))


def sources(root=ROOT):
    return sorted({path for folder in CORE_FOLDERS for path in (root / 'Spira' / folder).rglob('*.swift')}
                  | {root / 'Spira' / file for file in CORE_FILES})


def validate_sdk_source(path):
    # FoundationXML is Foundation's portable XML parser module, not a native UI capability.
    if set(swift_imports(path)) - {'Foundation', 'FoundationXML'}:
        raise SystemExit(f"{path.relative_to(ROOT)}: platform import in SDK contract")
    if re.search(r'\b(?:FileManager|Bundle|UserDefaults|ProcessInfo|Thread)\b|(?:Data|XMLParser)\s*\(contentsOf:', code(path)):
        raise SystemExit(f'{path.relative_to(ROOT)}: host I/O dependency in SDK contract')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    core = sources()
    forbidden = re.compile(r"\b(?:Bundle|FileManager|UserDefaults|ProcessInfo|NativeGestureTemplateResolution|GestureContentCatalog|L10n|LocalizationContext|SystemVolume|DisplayBrightness|ConfigurationControlClient|ExtensionRepository)\b")
    for path in core:
        if forbidden.search(code(path)) or live_io(path):
            raise SystemExit(f'{path.relative_to(ROOT)}: live host dependency in Core')
        for name in swift_imports(path):
            if name not in {'Foundation', 'CoreGraphics', 'SpiraExtensionKit'}:
                raise SystemExit(f'{path.relative_to(ROOT)}: forbidden Core import {name}')
    common = ['swiftc', '-module-cache-path', str(args.output / 'ModuleCache')]
    sdk = sorted((ROOT / 'Packages/SpiraExtensionKit/Sources/SpiraExtensionKit').glob('*.swift'))
    for path in sdk:
        validate_sdk_source(path)
    load_compiler().run(common + ['-emit-module', '-parse-as-library', '-module-name', 'SpiraExtensionKit',
                             '-emit-module-path', str(args.output / 'SpiraExtensionKit.swiftmodule'),
                             *map(str, sdk)], check=True, cwd=ROOT)
    command = common + ['-typecheck', '-parse-as-library', '-module-name', 'SpiraGestureCore',
                        '-I', str(args.output), *map(str, core)]
    load_compiler().run(command, check=True, cwd=ROOT)
    # A real negative compile proves a host type cannot leak into this source graph.
    probe = args.output / 'HostDependencyProbe.swift'
    probe.write_text('import SpiraExtensionKit\nstruct HostDependencyProbe { let configuration: SpiraConfiguration; let loader: ExtensionPackageLoader; let client: ConfigurationControlClient; let executor: ActionExecutor; let nativeCapture: NativeWindowCapture; let system: SystemActionAdapter }\n')
    try:
        result = load_compiler().run(command + [str(probe)], capture_output=True, text=True, check=False, cwd=ROOT)
        if result.returncode == 0 or not all(f"cannot find type '{name}'" in result.stderr for name in ('SpiraConfiguration', 'ExtensionPackageLoader', 'ConfigurationControlClient', 'ActionExecutor', 'NativeWindowCapture', 'SystemActionAdapter')):
            raise SystemExit('Core boundary failed: host configuration must remain unavailable.')
    finally:
        probe.unlink(missing_ok=True)
    print(f'Interaction/action Core compiled independently ({len(core)} sources); host-dependency rejection passed.')


if __name__ == '__main__':
    main()
