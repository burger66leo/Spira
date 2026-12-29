#!/usr/bin/env python3
"""Apply the daily Scheme menu to the current user's ignored Xcode preferences."""
import getpass
import json
from pathlib import Path
import plistlib
import subprocess

ROOT = Path(__file__).resolve().parents[2]
SUFFIX = ".xcscheme_^#shared#^_"


def configure(container, names, suppressed):
    path = container / "xcuserdata" / f"{getpass.getuser()}.xcuserdatad" / "xcschemes" / "xcschememanagement.plist"
    data = plistlib.loads(path.read_bytes()) if path.exists() else {}
    state = data.setdefault("SchemeUserState", {})
    for retired in ("Spira Licensing", "Spira Lemon Test", "Spira License Simulation", "Spira Settings Isolation", "SpiraIsolationHost", "SpiraIsolationSettings"):
        state.pop(retired + SUFFIX, None)
    for order, name in enumerate(names):
        state.setdefault(name + SUFFIX, {}).update(isShown=name == "Spira", orderHint=order)
    autocreation = data.setdefault("SuppressBuildableAutocreation", {})
    for identifier in suppressed:
        autocreation.setdefault(identifier, {})["primary"] = True
    encoded = plistlib.dumps(data, sort_keys=False)
    if not path.exists() or path.read_bytes() != encoded:
        path.parent.mkdir(parents=True, exist_ok=True)
        temporary = path.with_suffix(".tmp")
        temporary.write_bytes(encoded)
        temporary.replace(path)
    print(f"Configured Scheme visibility: {path.relative_to(ROOT)}")


def main():
    project = ROOT / "Spira.xcodeproj"
    objects = json.loads(subprocess.check_output([
        "plutil", "-convert", "json", "-o", "-", str(project / "project.pbxproj")
    ]))["objects"]
    targets = {identifier: obj["name"] for identifier, obj in objects.items()
               if obj.get("isa") == "PBXNativeTarget"}
    shared = ["Spira", "Spira Settings Integration", "Spira Logic", "Spira Native Tests", "Spira Frontend"]
    configure(project, shared + sorted(set(targets.values()) - set(shared)), targets)
    configure(ROOT / "Packages/SpiraExtensionKit/.swiftpm/xcode",
              ["SpiraExtensionKit", "spira"], ["SpiraExtensionKit", "spira", "SpiraExtensionKitTests"])


if __name__ == "__main__":
    main()
