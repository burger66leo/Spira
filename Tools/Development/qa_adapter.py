"""Generated loader. Install the pinned QA artifact explicitly before offline use."""

import hashlib
import json
import os
import re
import types
from pathlib import Path


def load():
    project = Path(__file__).resolve().parents[2]
    lock = json.loads((project / "devkit-qa-lock.json").read_text())
    digest = lock["sha256"]
    if (
        lock.get("schemaVersion") != 1
        or lock.get("apiVersion") != 1
        or not re.fullmatch("[0-9a-f]{64}", digest)
    ):
        raise ValueError("Unsupported QA pin")
    home = Path(os.environ.get("DEVKIT_HOME", "~/Library/Application Support/Devkit")).expanduser()
    path = home / "qa-runtimes" / digest / "qa_runtime.py"
    if not path.is_file() or path.is_symlink():
        raise RuntimeError(f"Install QA runtime from pinned Devkit commit {lock['commit']}")
    source = path.read_bytes()
    if hashlib.sha256(source).hexdigest() != digest:
        raise RuntimeError("QA artifact differs from pin")
    module = types.ModuleType("devkit_qa")
    module.__file__ = str(path)
    exec(compile(source, str(path), "exec"), module.__dict__)  # noqa: S102 - execute only the verified bytes above
    if module.API_VERSION != lock["apiVersion"]:
        raise RuntimeError("Incompatible QA API")
    return module
