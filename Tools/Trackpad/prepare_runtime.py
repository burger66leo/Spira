"""Run with Blender 5.2 --factory-startup --background --python <this file>.
Preserve the supplied USD export; remove authoring cameras/lights in runtime copy.
"""
from pathlib import Path
from pxr import Usd, UsdUtils

root = Path(__file__).resolve().parents[2]
source = root / 'Assets/Trackpad/Exports/magicTrackPad.usdc'
target = root / 'Spira/Resources/Models/MagicTrackpad.usdc'
stage = Usd.Stage.Open(str(source))
removed = []
for prim in list(stage.Traverse()):
    if prim.GetTypeName() == 'Camera' or prim.GetTypeName().endswith('Light'):
        path = prim.GetPath()
        parent = prim.GetParent()
        stage.RemovePrim(path)
        removed.append(str(path))
        if parent.GetTypeName() == 'Xform' and not parent.GetChildren():
            stage.RemovePrim(parent.GetPath())
target.parent.mkdir(parents=True, exist_ok=True)
stage.GetRootLayer().Export(str(target))
_, assets, unresolved = UsdUtils.ComputeAllDependencies(str(target))
if assets or unresolved:
    raise RuntimeError(f'Runtime resource is not self-contained: {assets}, {unresolved}')
print(f'Prepared {target.name}; removed {removed}; no external dependencies.')
