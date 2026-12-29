#!/usr/bin/env python3
"""Negative fixtures establish that the localization gate actually rejects regressions."""
from pathlib import Path
import json
import shutil
import subprocess
import tempfile
import unittest
ROOT = Path(__file__).resolve().parents[2]

class CatalogGateTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        for folder in ['Spira', 'SpiraTests', 'Tools', 'Spira.xcodeproj']:
            for path in (ROOT / folder).rglob('*'):
                if path.suffix not in ['.swift', '.xcstrings', '.json', '.pbxproj']: continue
                destination = self.root / path.relative_to(ROOT)
                destination.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(path, destination)
    def gate(self):
        return subprocess.run(['python3', str(ROOT / 'Tools/Localization/check.py'), '--root', str(self.root)], capture_output=True, text=True)
    def change(self, edit):
        path = self.root / 'Spira/Resources/Localization/Common.xcstrings'
        catalog = json.loads(path.read_text())
        edit(catalog)
        path.write_text(json.dumps(catalog))
    def testValidFixture(self):
        result = self.gate()
        self.assertEqual(result.returncode, 0, result.stderr)
    def testMissingLocale(self):
        self.change(lambda c: c['strings']['common.save']['localizations'].pop('zh-Hant'))
        self.assertIn('locale coverage', self.gate().stderr)
    def testEveryLocaleIsRequired(self):
        for locale in ['zh-Hant', 'zh-Hans', 'ja', 'en', 'fr', 'it', 'de', 'es']:
            with self.subTest(locale=locale):
                path = self.root / 'Spira/Resources/Localization/Common.xcstrings'
                original = path.read_text()
                self.change(lambda c: c['strings']['common.save']['localizations'].pop(locale))
                self.assertIn('locale coverage', self.gate().stderr)
                path.write_text(original)

    def testLanguageEndonymsCannotBeTranslatedByInterfaceLocale(self):
        path = self.root / 'Spira/Resources/Localization/Settings.xcstrings'
        catalog = json.loads(path.read_text())
        catalog['strings']['settings.languageEnglish']['localizations']['fr']['stringUnit']['value'] = 'Anglais'
        path.write_text(json.dumps(catalog))
        self.assertIn('language endonym must be invariant', self.gate().stderr)

    def testEndonymPolicyDoesNotAllowChineseInOrdinaryEnglishCopy(self):
        self.change(lambda c: c['strings']['common.save']['localizations']['en']['stringUnit'].update(value='儲存'))
        self.assertIn('Chinese in English', self.gate().stderr)

    def testMissingPluralCategory(self):
        path = self.root / 'Spira/Resources/Localization/Settings.xcstrings'
        catalog = json.loads(path.read_text())
        catalog['strings']['settings.zoneCount']['localizations']['fr']['variations']['plural'].pop('one')
        path.write_text(json.dumps(catalog))
        self.assertIn('missing plural forms', self.gate().stderr)

    def testBundledMetadataRequiresAllLanguages(self):
        path = self.root / 'Spira/Resources/Extensions/resolve/manifest.json'
        value = json.loads(path.read_text())
        value['configurations'][0]['title'].pop('ja')
        path.write_text(json.dumps(value))
        self.assertIn('bundled metadata locale coverage', self.gate().stderr)

    def testBundledGuideRequiresAllLanguages(self):
        path = self.root / 'Spira/Resources/Extensions/codex/manifest.json'
        value = json.loads(path.read_text())
        value['guide'].pop('en')
        path.write_text(json.dumps(value))
        self.assertIn('bundled guide locale coverage', self.gate().stderr)

    def testSelectionAndCatalogPolicyMustMatch(self):
        path = self.root / 'Spira/Domain/Support/AppLanguageMode.swift'
        path.write_text(path.read_text().replace('case french = "fr"', 'case french = "fr-FR"'))
        self.assertIn('selection/catalog policy mismatch', self.gate().stderr)

    def testXcodeRegionsMustMatchResources(self):
        path = self.root / 'Spira.xcodeproj/project.pbxproj'
        path.write_text(path.read_text().replace('knownRegions = (', 'knownRegions = (\n            ko,'))
        self.assertIn('knownRegions/catalog policy mismatch', self.gate().stderr)

    def testEmptyTranslation(self):
        self.change(lambda c: c['strings']['common.save']['localizations']['zh-Hans']['stringUnit'].update(value=''))
        self.assertIn('unfinished', self.gate().stderr)
    def testPlaceholderMismatch(self):
        self.change(lambda c: c['strings']['common.save']['localizations']['zh-Hans']['stringUnit'].update(value='保存 %@'))
        self.assertIn('placeholder mismatch', self.gate().stderr)
    def testDuplicateKey(self):
        path = self.root / 'Spira/Resources/Localization/Common.xcstrings'
        # Catalog formatting may vary; insert an unambiguous duplicate top-level member.
        text = '{"sourceLanguage":"en",' + path.read_text().lstrip()[1:]
        path.write_text(text)
        self.assertIn('Duplicate JSON key', self.gate().stderr)
    def testUnlocalizedUIAndWireValue(self):
        path = self.root / 'Spira/UI/Settings/LocalizationRegression.swift'
        path.write_text('import SwiftUI\nlet a = Text("Forgot translation")\nlet b = Text(action.type.rawValue)\n')
        result = self.gate()
        self.assertIn('unlocalized UI source', result.stderr)
        self.assertIn('wire value', result.stderr)
    def testConditionalAndMultilineLiteral(self):
        path = self.root / 'Spira/UI/Settings/LocalizationRegression.swift'
        path.write_text('let a = Text(flag ? "Hidden copy" : L10n.Settings.name)\nlet b = Text(\n "Multiline copy")\n')
        result = self.gate()
        self.assertIn('Hidden copy', result.stderr)
        self.assertIn('Multiline copy', result.stderr)
    def testUndefinedResource(self):
        path = self.root / 'Spira/UI/Settings/LocalizationRegression.swift'
        path.write_text('let a = L10n.Settings.doesNotExist\n')
        self.assertIn('undefined accessor', self.gate().stderr)

    def subtitle(self, locale, text):
        path = self.root / 'Spira/Resources/Localization/Settings.xcstrings'
        catalog = json.loads(path.read_text())
        catalog['strings']['settings.triggerMotionHelp']['localizations'][locale]['stringUnit']['value'] = text
        path.write_text(json.dumps(catalog))

    def testSubtitleBudgetsAcceptBoundaryAndRejectLongCopyInEveryLocale(self):
        policy = json.loads((self.root / 'Tools/Localization/subtitle_limits.json').read_text())
        for locale, limit in policy['limits'].items():
            with self.subTest(locale=locale):
                letter = 'a' if locale == 'en' else '字'
                self.subtitle(locale, letter * limit)
                self.assertEqual(self.gate().returncode, 0)
                self.subtitle(locale, letter * (limit + 1))
                result = self.gate()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(f'Subtitle too long: Settings:settings.triggerMotionHelp:{locale}', result.stderr)
                self.subtitle(locale, letter * limit)

    def testRemovedSubtitleCannotLeaveAStaleBudget(self):
        path = self.root / 'Tools/Localization/subtitle_limits.json'
        policy = json.loads(path.read_text())
        policy['resources']['Settings'].append('settings.removedSubtitle')
        path.write_text(json.dumps(policy))
        self.assertIn('Stale subtitle resource', self.gate().stderr)

if __name__ == '__main__': unittest.main()
