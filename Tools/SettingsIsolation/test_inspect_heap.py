import tempfile
import unittest
from pathlib import Path

from inspect_heap import compare, inspect


class HeapInspectionTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    def report(self, filename, types, pid=283, launch="2026-10-05 20:00:00.000 +0800"):
        path = self.root / filename
        rows = "\n".join(f"  1  64  64.0   {name:<85} Swift   Spira" for name in types)
        path.write_text(f"Process: Spira [{pid}]\nLaunch Time: {launch}\nPhysical footprint: 270.0M\n"
                        f"All zones: {len(types)} nodes ({64*len(types)} bytes)\n"
                        f"COUNT BYTES AVG CLASS_NAME TYPE BINARY\n{rows}\n")
        return path

    def opened(self):
        return self.report("opened.txt", ["SettingsFeatureModel", "TrackpadHostView", "TrackpadSceneController", "ARView"])

    def testMetadataAndHostingObjectsAreNotSettingsInstances(self):
        closed = self.report("closed.txt", ["ReferenceWritableKeyPath<SettingsFeatureModel, String>",
                                          "SwiftUI.State<TrackpadSceneController>", "NSHostingViewBase"])
        result = compare(self.opened(), [closed])
        self.assertTrue(result["settingsObjectReleaseVerified"])
        self.assertEqual(result["closed"][0]["hostingBases"], 1)

    def testLingeringControllerIsRejectedEvenWhenRendererHasGone(self):
        with self.assertRaisesRegex(ValueError, "objects remain"):
            compare(self.opened(), [self.report("closed.txt", ["Spira.TrackpadSceneController"])])

    def testSameAppNameFromDifferentProcessIsRejected(self):
        with self.assertRaisesRegex(ValueError, "different process"):
            compare(self.opened(), [self.report("closed.txt", ["NSHostingViewBase"], pid=53973)])

    def testReusedPidWithNewLaunchTimeIsRejected(self):
        with self.assertRaisesRegex(ValueError, "different process"):
            compare(self.opened(), [self.report("closed.txt", ["NSHostingViewBase"], launch="later")])

    def testTruncatedTableCannotProveZeroInstances(self):
        path = self.opened()
        path.write_text(path.read_text().replace("  1  64  64.0   ARView", "  removed  ARView"))
        with self.assertRaisesRegex(ValueError, "Incomplete heap"):
            inspect(path)

    def testOpenReportMustShowTheObjectsExisted(self):
        with self.assertRaisesRegex(ValueError, "open report"):
            compare(self.report("open.txt", ["NSHostingViewBase"]), [self.report("close.txt", ["NSHostingViewBase"])])


if __name__ == "__main__":
    unittest.main()
