import tempfile
import unittest
from pathlib import Path
import check_links


class DocumentationLinksTests(unittest.TestCase):
    def test_tools_assets_and_project_skills_are_audited_including_new_files(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'README.md').write_text('# Repository\n')
            (root / 'AGENTS.md').write_text('[owner](docs/owner.md#rules)\n')
            owner = root / 'docs/owner.md'
            owner.parent.mkdir()
            owner.write_text('# Owner\n## Rules\n')
            for name in ('Tools/Preview/README.md', 'Assets/Model/README.md', '.agents/skills/example/SKILL.md'):
                path = root / name
                path.parent.mkdir(parents=True)
                path.write_text('[missing](missing.md)\n')
            errors, count = check_links.audit(root)
            self.assertEqual(count, 6)
            self.assertEqual(len(errors), 3)
            self.assertTrue(any('Tools/Preview/README.md' in error for error in errors))
            self.assertTrue(any('Assets/Model/README.md' in error for error in errors))
            self.assertTrue(any('.agents/skills/example/SKILL.md' in error for error in errors))
            owner.write_text('# Owner\n## Renamed\n')
            self.assertTrue(any('AGENTS.md: missing #rules' in error for error in check_links.audit(root)[0]))

    def test_community_guides_and_templates_are_checked(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / '.github').mkdir()
            for name in ('CONTRIBUTING.md', 'SECURITY.md', 'NOTICES.md', '.github/pull_request_template.md'):
                (root / name).write_text('[missing](absent.md)')
            errors, count = check_links.audit(root)
            self.assertEqual(count, 4)
            self.assertEqual(len(errors), count)

    def test_generated_directories_and_external_skill_symlinks_are_not_audited(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'README.md').write_text('# Repository\n')
            for folder in ('Tools/.build', 'Tools/Preview/node_modules', 'Assets/build'):
                path = root / folder / 'README.md'
                path.parent.mkdir(parents=True)
                path.write_text('[generated](missing.md)\n')
            outside = root / 'outside'
            outside.mkdir()
            (outside / 'SKILL.md').write_text('[external](missing.md)\n')
            skills = root / '.agents/skills'
            skills.mkdir(parents=True)
            (skills / 'external').symlink_to(outside, target_is_directory=True)
            self.assertEqual(check_links.audit(root), ([], 1))

    def test_move_or_heading_change_breaks_the_referencing_link(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'docs').mkdir()
            (root / 'README.md').write_text('[guide](docs/guide.md#current-contract)\n')
            guide = root / 'docs/guide.md'
            guide.write_text('# Guide\n## Current contract\n')
            self.assertEqual(check_links.audit(root)[0], [])
            guide.write_text('# Guide\n## New contract\n')
            self.assertIn('missing #current-contract', check_links.audit(root)[0][0])
            guide.rename(root / 'docs' / 'renamed.md')
            self.assertIn('missing docs/guide.md', check_links.audit(root)[0][0])

    def test_local_fragments_duplicates_unicode_and_examples(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'docs').mkdir()
            (root / 'README.md').write_text(
                '# Read `API`\n## 重複\n## 重複\n'
                '[self](#read-api) [duplicate](#重複-1) [remote](https://example.invalid/#unknown)\n'
                '```md\n[illustration](missing.md#missing)\n```\n')
            self.assertEqual(check_links.audit(root)[0], [])
