#!/usr/bin/env python3
"""Compare complete `heap -sortBySize` reports from one process lifetime."""
import argparse
import hashlib
import json
from pathlib import Path
import re

UI_TYPES = ("SettingsFeatureModel", "TrackpadHostView", "TrackpadSceneController", "ARView")


def inspect(path: Path) -> dict:
    raw = path.read_bytes()
    text = raw.decode("utf-8")
    process = re.search(r"^Process:\s+.+?\[(\d+)\]", text, re.M)
    launch = re.search(r"^Launch Time:\s+(.+)$", text, re.M)
    footprint = re.search(r"^Physical footprint:\s+([\d.]+)([KMGT]?)", text, re.M)
    totals = re.search(r"All zones:\s+(\d+) nodes \((\d+) bytes\)", text)
    if not all((process, launch, footprint, totals)) or "CLASS_NAME" not in text:
        raise ValueError(f"Missing heap report metadata: {path}")
    rows = re.findall(r"^\s*(\d+)\s+(\d+)\s+[\d.]+\s{2,}(.+)$", text, re.M)
    if (sum(int(row[0]) for row in rows), sum(int(row[1]) for row in rows)) != tuple(map(int, totals.groups())):
        raise ValueError(f"Incomplete heap table: {path}")
    counts = {name: 0 for name in UI_TYPES}
    hosting = textures = engines = 0
    for count, _, columns in rows:
        name = re.split(r"\s{2,}", columns.strip())[0]
        for ui_type in UI_TYPES:
            if name in (ui_type, "Spira." + ui_type):
                counts[ui_type] += int(count)
        if name == "NSHostingViewBase":
            hosting += int(count)
        if re.fullmatch(r"AGX\w*FamilyTexture", name):
            textures += int(count)
        if name == "re::Engine":
            engines += int(count)
    scale = {"": 1, "K": 1024, "M": 1024**2, "G": 1024**3, "T": 1024**4}[footprint[2]]
    return {"path": str(path.resolve()), "sha256": hashlib.sha256(raw).hexdigest(),
            "pid": int(process[1]), "launchTime": launch[1],
            "footprintBytesRounded": round(float(footprint[1]) * scale),
            "mallocBytes": int(totals[2]), "uiObjects": counts,
            "hostingBases": hosting, "driverTextures": textures, "sharedEngineObjects": engines}


def compare(opened: Path, closed: list[Path]) -> dict:
    if not closed:
        raise ValueError("At least one post-close report is required")
    before = inspect(opened)
    after = [inspect(path) for path in closed]
    if any(value < 1 for value in before["uiObjects"].values()):
        raise ValueError("The open report must contain all four Settings/3D object types")
    for row in after:
        if (row["pid"], row["launchTime"]) != (before["pid"], before["launchTime"]):
            raise ValueError("Reports come from different process lifetimes")
        if any(row["uiObjects"].values()):
            raise ValueError(f"Settings/3D objects remain: {row['path']}")
    return {"schemaVersion": 1, "opened": before, "closed": after,
            "settingsObjectReleaseVerified": True,
            "limits": "Complete heap tables verify absence of the named object types at these snapshots. "
                      "This does not prove absence of every leak, identify GPU backing sizes, or verify the UI action. "
                      "Footprint values are rounded by heap. Retain memgraphs and UI observations separately."}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--opened", required=True, type=Path)
    parser.add_argument("--closed", required=True, type=Path, nargs="+")
    args = parser.parse_args()
    try:
        print(json.dumps(compare(args.opened, args.closed), indent=2))
    except (ValueError, OSError) as error:
        parser.exit(1, str(error) + "\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
