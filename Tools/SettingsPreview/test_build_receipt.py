import tempfile
import json
import unittest
from pathlib import Path
import build_receipt as receipt


class BuildReceiptTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.app = self.root / '.build/preview/SpiraSettingsPreview.app'
        self.binary = self.app / 'Contents/MacOS/SpiraSettingsPreview'
        self.source = self.root / 'Spira/UI/View.swift'
        for path in [self.binary, self.source]:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text('initial')
        (self.root/'ui-visual.json').write_text(json.dumps({'sourceInputs':['Spira/*','Packages/*']}))
        package=self.root/'Packages/Example/Package.swift';package.parent.mkdir(parents=True);package.write_text('fixture')
        self.toolchain = {'swift': 'fixture'}

    def update(self, action):
        if action == 'record':
            receipt.update(self.root, self.app, 'prepare', self.toolchain)
        receipt.update(self.root, self.app, action, self.toolchain)

    def test_unchanged_build_is_reusable(self):
        self.update('record')
        self.update('verify')

    def test_missing_receipt_and_executable_fail(self):
        with self.assertRaisesRegex(ValueError, 'receipt missing'):
            self.update('verify')
        self.binary.unlink()
        with self.assertRaisesRegex(ValueError, 'executable missing'):
            self.update('record')

    def test_source_resource_binary_library_and_toolchain_changes_fail(self):
        for relative in ['Spira/UI/View.swift', 'Spira/Resources/image.png',
                         'Packages/SpiraExtensionKit/Tests/PublicAuthorSDKTests/Fixtures/CalDays/caldays.json',
                         '.build/preview/SpiraSettingsPreview.app/Contents/MacOS/SpiraSettingsPreview',
                         '.build/preview-cache/sdk/libSpiraExtensionKit.dylib']:
            with self.subTest(path=relative):
                path = self.root / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text('initial')
                self.update('record')
                path.write_text('changed')
                with self.assertRaisesRegex(ValueError, 'stale or modified'):
                    self.update('verify')
        self.update('record')
        self.toolchain['swift'] = 'different'
        with self.assertRaisesRegex(ValueError, 'stale or modified'):
            self.update('verify')

    def test_unrelated_document_does_not_invalidate_declared_product_inputs(self):
        self.update('record')
        (self.root/'unrelated.md').write_text('new task')
        self.update('verify')

    def test_interrupted_build_and_changed_inputs_fail(self):
        self.update('record')
        self.update('prepare')
        with self.assertRaisesRegex(ValueError, 'did not finish'):
            self.update('verify')
        self.source.write_text('changed during compile')
        with self.assertRaisesRegex(ValueError, 'changed during build'):
            receipt.update(self.root, self.app, 'record', self.toolchain)

    def test_adding_source_invalidates_build_but_package_cache_does_not(self):
        self.update('record')
        cache = self.root / 'Packages/Example/.build/cache'
        cache.parent.mkdir(parents=True)
        cache.write_text('cache')
        self.update('verify')
        (self.source.parent / 'Added.swift').write_text('added')
        with self.assertRaisesRegex(ValueError, 'stale or modified'):
            self.update('verify')


if __name__ == '__main__':
    unittest.main()

class RecipeIsolationTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name)
        recipes={'shared':['Spira/Common/*','Packages/SDK/*'],
                 'settings':['Spira/Settings/*'],'edge':['Spira/Edge/*'],
                 'ring':['Spira/Ring/*'],'sdk':['Packages/SDK/*']}
        (self.root/'ui-visual.json').write_text(json.dumps({'buildInputs':recipes}))
        for name in ['Spira/Common/Shared.swift','Spira/Settings/View.swift','Spira/Ring/View.swift',
                     'Spira/Edge/View.swift','Packages/SDK/API.swift']:
            p=self.root/name;p.parent.mkdir(parents=True,exist_ok=True);p.write_text('initial')
        self.cache=self.root/'.build/preview-cache'
        for name in receipt.SDK_FILES:
            p=self.cache/'sdk'/name;p.parent.mkdir(parents=True,exist_ok=True);p.write_text('compiled')
        self.apps={}
        for recipe,stem in [('settings','SpiraSettingsPreview'),('edge','SpiraEdgePreview'),('ring','SpiraRingPreview')]:
            app=self.cache/'apps'/(stem+'.app');p=app/'Contents/MacOS'/stem
            p.parent.mkdir(parents=True);p.write_text('compiled');self.apps[recipe]=app

    def update(self,recipe,action):
        product=self.cache/'sdk' if recipe=='sdk' else self.apps[recipe]
        receipt.update(self.root,product,action,{'swift':'fixture'},recipe)

    def record(self,recipe):
        self.update(recipe,'prepare');self.update(recipe,'record')

    def test_recipe_specific_edits_do_not_invalidate_other_products(self):
        for recipe in self.apps:self.record(recipe)
        (self.root/'Spira/Ring/View.swift').write_text('changed')
        self.update('settings','verify');self.update('edge','verify')
        with self.assertRaisesRegex(ValueError,'stale'):self.update('ring','verify')
        (self.root/'Spira/Common/Shared.swift').write_text('shared change')
        for recipe in self.apps:
            with self.assertRaisesRegex(ValueError,'stale'):self.update(recipe,'verify')

    def test_sdk_changes_invalidate_dependents_but_unused_old_outputs_do_not(self):
        self.record('sdk');self.record('settings')
        (self.cache/'sdk/libSpiraHostClient.dylib').write_text('unused historical output')
        self.update('sdk','verify');self.update('settings','verify')
        (self.root/'Packages/SDK/API.swift').write_text('changed ABI')
        for recipe in ['sdk','settings']:
            with self.assertRaisesRegex(ValueError,'stale'):self.update(recipe,'verify')

    def test_incomplete_or_missing_sdk_output_cannot_be_reused(self):
        self.record('sdk');self.update('sdk','prepare')
        with self.assertRaisesRegex(ValueError,'did not finish'):self.update('sdk','verify')
        self.update('sdk','record')
        (self.cache/'sdk/SpiraExtensionIO.swiftmodule').unlink()
        with self.assertRaisesRegex(ValueError,'missing or invalid'):self.update('sdk','verify')

    def test_compiler_sources_share_recipe_membership_without_inlining_sdk_modules(self):
        files={p.relative_to(self.root).as_posix() for p in receipt.sources(self.root,'settings')}
        self.assertEqual(files,{'Spira/Common/Shared.swift','Spira/Settings/View.swift'})
        with self.assertRaisesRegex(ValueError,'Unknown Preview'):
            receipt.input_state(self.root,{},'typo')
