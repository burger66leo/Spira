#!/usr/bin/env python3
"""Evidence capture and owned-process cleanup for Settings integration."""
import json
from pathlib import Path
import re
import subprocess
import time


def wait_file(path, process, timeout=35):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if path.exists():
            return json.loads(path.read_text())
        failure = path.parent / "failure.json"
        if path.name != "failure.json" and failure.exists():
            raise RuntimeError("Integration failed: " + str(json.loads(failure.read_text()).get("message", "missing failure message")))
        if process.poll() is not None:
            raise RuntimeError(f"Process exited ({process.returncode}) before {path.name}")
        time.sleep(0.1)
    raise RuntimeError(f"Timed out waiting for {path}")


def command(args, destination):
    with destination.open("w") as output:
        subprocess.run(args, stdout=output, stderr=subprocess.STDOUT, check=True, timeout=45)


def footprint(pid, path):
    command(["vmmap", "-summary", str(pid)], path)
    match = re.search(r"^Physical footprint:\s+([\d.]+)([KMGT]?)", path.read_text(), re.M)
    if not match:
        raise RuntimeError("Missing physical footprint")
    return round(float(match[1]) * {"": 1, "K": 1024, "M": 1024**2, "G": 1024**3, "T": 1024**4}[match[2]])


def graph(pid, prefix, inspector):
    command(["leaks", f"--outputGraph={prefix}.memgraph", "--noContent", str(pid)], Path(str(prefix) + "-capture.txt"))
    heap = Path(str(prefix) + "-heap.txt")
    command(["heap", "-sortBySize", str(prefix) + ".memgraph"], heap)
    return inspector.inspect(heap)


def stop(process):
    if process is not None and process.poll() is None:
        process.terminate()
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait(timeout=5)


def interrupted(signum, frame):
    raise RuntimeError(f"Probe interrupted by signal {signum}")
