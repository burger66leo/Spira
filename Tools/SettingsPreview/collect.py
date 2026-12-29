"""Validate the inherited product output boundary; the Runner verifies finished frames."""
import importlib.util
import argparse
import json
import os
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]


def module(name):
    spec = importlib.util.spec_from_file_location('spira_visual_adapter', ROOT / 'Tools/Development/session_runtime.py')
    adapter = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(adapter)
    return adapter.load_module(name)


def validate_folder(folder):
    path = Path(folder).absolute()
    with module('operation_lifecycle.py').ResultWorkspace(ROOT, os.environ) as workspace:
        if workspace.owner or path.resolve() != path or path == workspace.path or not path.is_relative_to(workspace.path):
            raise ValueError('Preview output must remain inside its inherited operation workspace')
    return path


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Validate an inherited Preview output; frames are not recopied.')
    parser.add_argument('folder')
    parser.add_argument('--validate', action='store_true', required=True)
    args = parser.parse_args()
    validate_folder(args.folder)
