"""Verify documentation catches command drift without running examples."""
import json
from pathlib import Path
import tempfile
import unittest

from dev_commands import audit_commands
import check_links

MANIFEST = {'operations': {'check.edit': {}, 'check.handoff': {}, 'check.docs': {},
                           'check.test-native-core': {}, 'build.mac': {}},
            'aliases': {}, 'validation': {'intentOrder': ['edit', 'handoff']}}


class DevCommandTests(unittest.TestCase):
    def test_valid_inline_shell_continuations_families_and_shared_verbs(self):
        text = '''Use `./dev`, `./dev check`, `./dev info` and `./dev check test-*`.
```sh
./dev check handoff --plan \\
  --path "Tools/a file.py" --path=Tools/deleted.py
./dev build mac --reuse && ./dev check docs
scratch="$(./dev storage path sdk)"
./dev storage exec sdk -- swift build --package-path Packages/Example
```
'''
        self.assertEqual(audit_commands(text, MANIFEST), [])

    def test_retired_missing_and_unknown_entries_fail_with_line_numbers(self):
        errors = audit_commands('`./dev check core`\n`./dev build missing`\n'
                                '`./dev release`\n`./dev storage missing`\n'
                                '`./dev check nonexistent-*`', MANIFEST)
        self.assertEqual(len(errors), 5)
        self.assertIn('line 1: unknown dev operation: check.core', errors[0])
        self.assertIn('line 3: unknown dev verb: release', errors[2])

    def test_wrong_options_missing_values_and_malformed_quotes_fail(self):
        for command in ['check handoff --reuse', 'check docs --plan', 'build mac --path a',
                        'check handoff --path', 'check handoff --path=',
                        'check handoff --path --plan', 'check handoff --unknown',
                        'check handoff --path "unterminated']:
            with self.subTest(command=command):
                self.assertTrue(audit_commands('`./dev ' + command + '`', MANIFEST))

    def test_comments_and_non_shell_illustrations_are_not_commands(self):
        text = '''```sh
# ./dev check retired
./dev check docs # ./dev check retired
```
```md
Illustration: `./dev check invented`
```
'''
        self.assertEqual(audit_commands(text, MANIFEST), [])

    def test_manifest_changes_invalidate_skill_examples_and_report_the_owner(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / 'README.md').write_text('# Repository\n')
            skill = root / '.agents/skills/example/SKILL.md'
            skill.parent.mkdir(parents=True)
            skill.write_text('Use `./dev check docs`.\n')
            manifest = root / 'devkit-project.json'
            manifest.write_text(json.dumps(MANIFEST))
            self.assertEqual(check_links.audit(root), ([], 2))
            updated = json.loads(manifest.read_text())
            del updated['operations']['check.docs']
            manifest.write_text(json.dumps(updated))
            errors, count = check_links.audit(root)
            self.assertEqual(count, 2)
            self.assertEqual(errors, ['.agents/skills/example/SKILL.md: line 1: unknown dev operation: check.docs'])

    def test_alias_must_resolve_to_a_real_operation(self):
        manifest = dict(MANIFEST, aliases={'check.quick': 'check.docs', 'check.broken': 'check.missing'})
        self.assertEqual(audit_commands('`./dev check quick`', manifest), [])
        self.assertTrue(audit_commands('`./dev check broken`', manifest))


if __name__ == '__main__':
    unittest.main()
