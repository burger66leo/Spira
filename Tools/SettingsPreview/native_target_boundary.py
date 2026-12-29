"""Inspect actual generated Xcode target membership, not folder names or runtime guards."""
from pathlib import PurePosixPath
import json
import subprocess


def load_project(path):
    return json.loads(subprocess.check_output(['plutil', '-convert', 'json', '-o', '-', str(path)]))


def target_graph(project):
    objects = project['objects']
    paths = {}
    def visit(key, parent=PurePosixPath('.')):
        item = objects[key]
        base = PurePosixPath('.') if item.get('sourceTree') == 'SOURCE_ROOT' else parent
        path = base / item.get('path', '')
        if item['isa'] == 'PBXFileReference':
            paths[key] = str(path)
        elif item['isa'] == 'PBXGroup':
            for child in item.get('children', []):
                visit(child, path)
    visit(objects[project['rootObject']]['mainGroup'])
    result = {}
    for item in objects.values():
        if item.get('isa') != 'PBXNativeTarget':
            continue
        sources = set()
        for phase in item.get('buildPhases', []):
            phase = objects[phase]
            if phase['isa'] == 'PBXSourcesBuildPhase':
                for build in phase.get('files', []):
                    ref = objects[build].get('fileRef')
                    if ref not in paths:
                        raise ValueError('Unresolved source file reference: ' + str(ref))
                    sources.add(paths[ref])
        products = {objects[key]['productName'] for key in item.get('packageProductDependencies', [])}
        result[item['name']] = {'sources': sources, 'products': products}
    return result


def audit(graph):
    errors = []
    required = {'Spira', 'SpiraSettings', 'SpiraSettingsValidation', 'SpiraAuthorCLI'}
    for name in required - graph.keys():
        errors.append('Missing native target: ' + name)
    helper_forbidden = ('Spira/Actions/', 'Spira/Platform/Hardware/', 'Spira/Platform/Input/',
                        'Spira/Platform/Controls/', 'Spira/Platform/Permissions/', 'Spira/Platform/Automation/',
                        'Spira/Platform/Actions/Windows/', 'Spira/App/Presentation/')
    helper_files = {'Spira/App/Automation/ConfigurationControlService.swift', 'Spira/Configuration/ConfigurationStore.swift', 'Spira/Configuration/ConfigurationEngine.swift',
                    'Spira/Configuration/Preferences/PreferenceStore.swift', 'Spira/App/AppCoordinator.swift',
                    'Spira/App/InteractionController.swift', 'Spira/App/Startup/ActionLiveComposition.swift',
                    'Spira/App/Startup/InputLiveComposition.swift', 'Spira/App/Updates/AppUpdateService.swift',
                    'Spira/App/Settings/SettingsServiceOwner.swift',
                    'Spira/App/Settings/SettingsHelperLauncher.swift', 'Spira/App/Settings/ShortcutTestLiveComposition.swift',
                    'Spira/Platform/Actions/SystemActionAdapter.swift', 'Spira/Platform/Actions/KeyboardShortcutExecutor.swift'}
    for name in required & graph.keys():
        target = graph[name]
        if name == 'SpiraAuthorCLI':
            expected = {'Packages/SpiraExtensionKit/Sources/SpiraCLI/'+file for file in
                        ('Entry.swift','AuthorCLI.swift','ExtensionCommand.swift','ExtensionScaffold.swift','ExtensionInit.swift','BundledCLI.swift','CLIInstallation.swift','AppHandoff.swift','ControlCommands.swift','NativeGestureCommands.swift')}
            expected.add('Spira/Platform/CLI/CommandEntryInstallation.swift')
            if target['sources'] != expected:
                errors.append('SpiraAuthorCLI: author source allowlist drifted')
            if target['products'] != {'SpiraExtensionKit','SpiraExtensionIO','SpiraControlClient'}:
                errors.append('SpiraAuthorCLI: forbidden package product or missing author dependency')
            continue
        helper = name != 'Spira'
        for source in sorted(target['sources']):
            forbidden = source in helper_files or source.startswith(helper_forbidden) if helper else source.startswith('Spira/UI/Settings/')
            if forbidden:
                errors.append(f'{name}: forbidden source {source}')
        forbidden_products = {'Sparkle', 'SpiraHostClient', 'SpiraControlClient'} if helper else {'SpiraSymbolsUI'}
        for product in sorted(target['products'] & forbidden_products):
            errors.append(f'{name}: forbidden package product {product}')
    return errors
