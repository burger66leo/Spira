#!/usr/bin/env python3
"""Spira bridge to its existing, immutable Apple execution bundle. No compiler policy."""
from functools import lru_cache
from pathlib import Path
import runpy
import sys


@lru_cache(maxsize=1)
def load_compiler():
    adapter = runpy.run_path(str(Path(__file__).with_name('session_runtime.py')))
    return adapter['load_module']('apple_compile.py')


if __name__ == '__main__':
    raise SystemExit(load_compiler().main(sys.argv[1:]))
