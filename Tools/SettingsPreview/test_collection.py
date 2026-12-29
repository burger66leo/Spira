"""Preview validates its inherited boundary without copying finished PNGs."""
import contextlib
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch
import collect


class CollectionTests(unittest.TestCase):
    def test_only_an_inherited_child_directory_is_accepted(self):
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory).resolve(); frames=root/'frames';frames.mkdir()
            workspace=SimpleNamespace(owner=False, path=root)
            runtime=SimpleNamespace(ResultWorkspace=lambda *_:contextlib.nullcontext(workspace))
            with patch.object(collect, 'module', return_value=runtime):
                self.assertEqual(collect.validate_folder(frames), frames)
                for path in [root,root.parent]:
                    with self.assertRaises(ValueError):collect.validate_folder(path)
                workspace.owner=True
                with self.assertRaises(ValueError):collect.validate_folder(frames)
            self.assertEqual(list(frames.iterdir()), [])
