#!/usr/bin/env python3
"""Catalog coverage and finite resource contracts; no Xcode or live app required."""
from pathlib import Path
import json
import re
import sys
from collections import Counter
ROOT = Path(sys.argv[sys.argv.index('--root') + 1]).resolve() if '--root' in sys.argv else Path(__file__).resolve().parents[2]
LOCALES = {'zh-Hant', 'zh-Hans', 'ja', 'en', 'fr', 'it', 'de', 'es'}
# Language choices identify themselves; only these finite names are invariant
# across locales, including Chinese/Japanese names in the English catalog.
LANGUAGE_ENDONYM_KEYS = {
    'settings.languageEnglish', 'settings.languageSimplifiedChinese',
    'settings.languageTraditionalChinese', 'settings.languageJapanese',
    'settings.languageFrench', 'settings.languageItalian',
    'settings.languageGerman', 'settings.languageSpanish',
}
PLURAL_FORMS = {locale: ({'other'} if locale in {'ja', 'zh-Hans', 'zh-Hant'} else {'one', 'many', 'other'} if locale in {'fr', 'it', 'es'} else {'one', 'other'}) for locale in LOCALES}
errors = []
def unique(pairs):
    result = {}
    for key, value in pairs:
        if key in result: errors.append(f'Duplicate JSON key: {key}')
        result[key] = value
    return result

def units(value):
    if 'stringUnit' in value: yield value['stringUnit']
    for variation in value.get('variations', {}).values():
        for item in variation.values(): yield from units(item)

def placeholders(text):
    # Ignore positional ordering, preserve argument index and type.
    found = re.findall(r'%(?:(\d+)\$)?(lld|ld|d|f|@)', text.replace('%%', ''))
    return Counter((int(index or i + 1), kind) for i, (index, kind) in enumerate(found))

catalogs = {}
for path in sorted((ROOT / 'Spira/Resources/Localization').glob('*.xcstrings')):
    catalog = json.loads(path.read_text(), object_pairs_hook=unique)
    catalogs[path.stem] = catalog['strings']
    if catalog['sourceLanguage'] != 'en': errors.append(f'{path.name}: source must be en')
    for key, entry in catalog['strings'].items():
        locales = entry.get('localizations', {})
        if set(locales) != LOCALES: errors.append(f'{path.name}:{key}: locale coverage {set(locales)}')
        english = list(units(locales.get('en', {})))
        expected = placeholders(english[-1]['value']) if english else Counter()
        for locale, value in locales.items():
            plural = value.get('variations', {}).get('plural')
            if 'plural' in locales.get('en', {}).get('variations', {}):
                if plural is None and PLURAL_FORMS[locale] == {'other'} and 'stringUnit' in value:
                    pass
                elif plural is None or not PLURAL_FORMS[locale].issubset(plural):
                    errors.append(f'{path.name}:{key}:{locale}: missing plural forms')
                elif set(plural) - {'zero', 'one', 'two', 'few', 'many', 'other'}:
                    errors.append(f'{path.name}:{key}:{locale}: invalid plural form')
            values = list(units(value))
            if not values: errors.append(f'{path.name}:{key}:{locale}: no translation')
            for unit in values:
                text = unit.get('value', '')
                if not text.strip() or unit.get('state') != 'translated': errors.append(f'{path.name}:{key}:{locale}: unfinished')
                if placeholders(text) != expected: errors.append(f'{path.name}:{key}:{locale}: placeholder mismatch')
                endonym = path.stem == 'Settings' and key in LANGUAGE_ENDONYM_KEYS
                if endonym and (not english or text != english[-1]['value']):
                    errors.append(f'{path.name}:{key}:{locale}: language endonym must be invariant')
                if locale == 'en' and not endonym and re.search(r'[\u4e00-\u9fff]', text): errors.append(f'{path.name}:{key}: Chinese in English')

# The product selection and resource release lists must advance together.
selection = (ROOT / 'Spira/Domain/Support/AppLanguageMode.swift').read_text()
if set(re.findall(r'case \w+ = \"([^\"]+)\"', selection)) != LOCALES:
    errors.append('Language selection/catalog policy mismatch')

project = (ROOT / 'Spira.xcodeproj/project.pbxproj').read_text()
regions = re.search(r'knownRegions = \((.*?)\);', project, re.S)
if regions is None or set(re.findall(r'[A-Za-z][A-Za-z-]*', regions[1])) - {'Base'} != LOCALES:
    errors.append('Xcode knownRegions/catalog policy mismatch; regenerate project.yml with XcodeGen')

# Bundled product metadata is translated independently of user-authored packages.
def localized_maps(value):
    if isinstance(value, dict):
        if 'en' in value and isinstance(value['en'], str): yield value
        else:
            for child in value.values(): yield from localized_maps(child)
    elif isinstance(value, list):
        for child in value: yield from localized_maps(child)
for path in (ROOT / 'Spira/Resources/Extensions').rglob('*.json'):
    metadata = json.loads(path.read_text(), object_pairs_hook=unique)
    if path.name == 'manifest.json':
        guide = metadata.pop('guide', None)
        if not isinstance(guide, dict) or set(guide) != LOCALES or any(not isinstance(v, str) or not v.strip() for v in guide.values()):
            errors.append(f'{path.relative_to(ROOT)}: bundled guide locale coverage')
    for translations in localized_maps(metadata):
        if set(translations) != LOCALES or any(not isinstance(v, str) or not v.strip() for v in translations.values()):
            errors.append(f'{path.relative_to(ROOT)}: bundled metadata locale coverage')

# Short subtitles have explicit copy budgets, separate from detailed help and errors.
# These are editorial character limits, not a guarantee of rendered line count.
subtitle_policy = json.loads((ROOT / 'Tools/Localization/subtitle_limits.json').read_text(), object_pairs_hook=unique)
limits = subtitle_policy['limits']
if set(limits) != LOCALES or any(type(limit) is not int or limit <= 0 for limit in limits.values()):
    errors.append('Subtitle limits must declare a positive character budget for each locale')
else:
    for table, keys in subtitle_policy['resources'].items():
        for key in keys:
            entry = catalogs.get(table, {}).get(key)
            if entry is None:
                errors.append(f'Stale subtitle resource: {table}:{key}')
                continue
            for locale, limit in limits.items():
                for unit in units(entry.get('localizations', {}).get(locale, {})):
                    text = unit.get('value', '')
                    if len(text) > limit:
                        errors.append(f'Subtitle too long: {table}:{key}:{locale}: {len(text)} characters exceeds {limit}')

source = (ROOT / 'Spira/Localization/L10n.swift').read_text()
references = re.findall(r'LocalizedStringResource\("([^"\n]+)"[^\n]*table: "([^"]+)"', source)
for key, table in references:
    if key not in catalogs.get(table, {}): errors.append(f'Undefined resource: {table}:{key}')
for table, catalog in catalogs.items():
    if table == 'InfoPlist': continue
    for key in catalog:
        if (key, table) not in references: errors.append(f'Unreferenced resource: {table}:{key}')
if re.search(r'LocalizedStringResource\((?!")', source): errors.append('Dynamic resource key in L10n')
if len(references) != len(set(references)): errors.append('Duplicate resource accessors')
# Production UI strings must retain a resource contract. Data/technical exceptions are explicit.
for path in (ROOT / 'Spira/UI').rglob('*.swift'):
    s = path.read_text()
    if re.search(r'Text\([^\n)]*\.rawValue\)|rawValue\.capitalized|Text\(preset\.title\)', s): errors.append(f'{path.relative_to(ROOT)}: enum wire value shown in UI')
    if re.search(r'(?:Text|Button|Label)\(\s*String\(localized:', s): errors.append(f'{path.relative_to(ROOT)}: resource erased before UI')
# Literal source audit is scoped to presentation initializer/description boundaries.
# Technical labels and data factory defaults are cataloged separately in the migration receipt.
exceptions = json.loads((ROOT / 'Tools/Localization/source_exceptions.json').read_text())
used_exceptions = set()
pattern = re.compile(r'(?:\b(?:Text|TextField|Button|Label|Picker|Toggle|Menu|LabeledContent|DisclosureGroup|ContentUnavailableView)|\.(?:help|accessibilityLabel|confirmationDialog|alert))\(')

def first_argument(source, start):
    """Balanced Swift expression scan, skipping string tokens and nested calls."""
    depth = 0
    cursor = start
    while cursor < len(source):
        character = source[cursor]
        if character == '"':
            cursor += 1
            while cursor < len(source):
                if source[cursor] == '\\': cursor += 2
                elif source[cursor] == '"':
                    cursor += 1
                    break
                else: cursor += 1
            continue
        if character in '([{': depth += 1
        elif character in ')]}':
            if depth == 0: break
            depth -= 1
        elif character == ',' and depth == 0: break
        cursor += 1
    return source[start:cursor].strip()

for path in (ROOT / 'Spira/UI').rglob('*.swift'):
    relative = str(path.relative_to(ROOT))
    source = path.read_text()
    # Remove actual comment lines, keeping URL-like data inside strings intact.
    source = re.sub(r'^\s*//[^\n]*', '', source, flags=re.M)
    for match in pattern.finditer(source):
        argument = first_argument(source, match.end())
        if argument.startswith('verbatim:'): continue
        for literal in re.findall(r'"((?:[^"\\]|\\.)*)"', argument):
            if literal in exceptions.get(relative, {}): used_exceptions.add((relative, literal))
            else: errors.append(f'{relative}: unlocalized UI source {literal}')
    if re.search(r'\bmessage\s*=\s*"[A-Za-z]', source): errors.append(f'{relative}: unlocalized message')
for path, literals in exceptions.items():
    for literal, reason in literals.items():
        if not reason or (path, literal) not in used_exceptions: errors.append(f'Stale/undocumented exception: {path}:{literal}')
# Detect nonexistent typed accessors used by any production source.
accessors = {table: set() for table in catalogs}
# The generated/static declarations are grouped by enum, not inferred from catalog key spelling.
for table, block in re.findall(r'    enum (\w+) \{(.*?)(?=    enum |\n\})', (ROOT / 'Spira/Localization/L10n.swift').read_text(), re.S):
    accessors[table] = set(re.findall(r'static (?:var|func) (\w+)', block))
for path in (ROOT / 'Spira').rglob('*.swift'):
    if path.name == 'L10n.swift': continue
    for table, name in re.findall(r'L10n\.(\w+)\.(\w+)', path.read_text()):
        if name not in accessors.get(table, set()): errors.append(f'{path.relative_to(ROOT)}: undefined accessor {table}.{name}')
all_callers = '\n'.join(path.read_text() for folder in ['Spira', 'SpiraTests', 'Tools']
                        for path in (ROOT / folder).rglob('*.swift') if path.name != 'L10n.swift')
used_accessors = set(re.findall(r'L10n\.(\w+)\.(\w+)', all_callers))
for table, names in accessors.items():
    for name in names:
        if (table, name) not in used_accessors: errors.append(f'Unused resource accessor: {table}.{name}')
if '--extraction' in sys.argv:
    extraction = json.loads(Path(sys.argv[sys.argv.index('--extraction') + 1]).read_text())
    extracted = set()
    for table, rows in extraction['tables'].items():
        for row in rows:
            key = row['key']
            extracted.add((key, table))
            if key not in catalogs.get(table, {}):
                errors.append(f'Unexpected extracted key: {table}:{key}')
                continue
            english = list(units(catalogs[table][key]['localizations']['en']))[-1]['value']
            normalize = lambda value: re.sub(r'%(\d+)\$', '%', value)
            if normalize(english) != normalize(row['value']): errors.append(f'Extraction/defaultValue drift: {table}:{key}')
    if extracted != set(references): errors.append('Compiler extraction does not match static accessor keys')
if errors:
    print('\n'.join(errors), file=sys.stderr)
    sys.exit(1)
print(f'Localization: {sum(map(len, catalogs.values()))} keys, {len(catalogs)} catalogs, {" / ".join(sorted(LOCALES))}; contracts passed.')
