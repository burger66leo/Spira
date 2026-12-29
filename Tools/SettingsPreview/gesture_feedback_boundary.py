"""Keep value rendering, preview fixtures and native window orchestration separate."""
import re
import json
import fnmatch


def audit(root, read_code):
    feature = root / 'Spira/UI/Feedback'
    errors = []
    legacy = root / 'Spira/UI/Preview'
    if legacy.exists() and list(legacy.glob('*.swift')):
        errors.append('Spira/UI/Preview: runtime feedback belongs in GestureFeedback or App/Presentation')
    if not feature.exists():
        return errors
    live = re.compile(r'\b(?:NSWorkspace|NSPanel|NSEvent|UserDefaults|AppStorage|InteractionController|GestureFeedbackController|CommandRingController|AppAppearanceScope)\b')
    for folder in ('Track', 'Dial', 'Rendering', 'Presentation', 'Layout', 'Windows'):
      for path in (feature / folder).glob('*.swift'):
          text = re.sub(r'#if DEBUG\b.*?#endif', '', read_code(path), flags=re.S)
          for match in live.finditer(text):
              errors.append(f'{path.relative_to(root)}: live dependency in feedback rendering {match[0]}')
          if re.search(r'\bGestureFeedbackFixture\b|SpiraConfiguration\s*\.\s*demo', text):
              errors.append(f'{path.relative_to(root)}: demo fixture leaked into runtime feedback')
    previews = [*(feature / 'PreviewSupport').rglob('*.swift'),
                *(root / 'Spira/UI/PreviewSupport').glob('*.swift')]
    for path in previews:
        source = path.read_text().strip()
        if not source.startswith('#if DEBUG') or not source.endswith('#endif'):
            errors.append(f'{path.relative_to(root)}: feedback preview must be Debug-only')
        for match in live.finditer(read_code(path)):
            errors.append(f'{path.relative_to(root)}: preview acquires live dependency {match[0]}')
    script = root / 'Tools/SettingsPreview/run.sh'
    if script.exists():
        source = script.read_text()
        if '-D EDGE_PREVIEW' in source:
            edge = source.split('-D EDGE_PREVIEW', 1)[1].split('\nelse\n', 1)[0]
            if 'Spira/UI/Feedback/Dial/' in edge or 'BackdropTypes.h' in edge:
                errors.append('Tools/SettingsPreview/run.sh: Edge preview must not depend on Ring rendering or its bridge')
        manifest = root/'ui-visual.json'
        if manifest.is_file():
            recipes=json.loads(manifest.read_text()).get('buildInputs',{})
            for name in ('settings', 'edge', 'ring'):
                patterns = recipes.get('shared', []) + recipes.get(name, [])
                for forbidden in ('Spira/Configuration/ConfigurationDocumentReader.swift', 'Spira/Configuration/ConfigurationEngine.swift', 'Spira/Configuration/ConfigurationStore.swift',
                                  'Spira/App/Automation/ConfigurationControlService.swift'):
                    if any(fnmatch.fnmatchcase(forbidden, pattern) for pattern in patterns):
                        errors.append(f'Preview {name}: host authority source {forbidden}')
                for required in ('ConfigurationDocumentPolicy', 'ConfigurationPlanner', 'InteractionOwnership', 'ConfigurationResolution'):
                    required_path = 'Spira/Configuration/' + required + '.swift'
                    if not any(fnmatch.fnmatchcase(required_path, pattern) for pattern in patterns):
                        errors.append(f'Preview {name}: missing shared pure source {required_path}')
            for pattern in recipes.get('shared',[])+recipes.get('edge',[]):
                ring_sources=list((feature/'Dial').rglob('*.swift'))
                includes_ring=any(fnmatch.fnmatchcase(path.relative_to(root).as_posix(),pattern) for path in ring_sources)
                if includes_ring or 'BackdropTypes.h' in pattern:
                    errors.append('Tools/SettingsPreview/run.sh: Edge preview must not depend on Ring rendering or its bridge')
        if 'preview_name=SpiraEdgePreview' not in source:
            errors.append('Tools/SettingsPreview/run.sh: Edge and Settings preview products must be distinct')
    return errors
