"""Offline delivery synchronization preserves source identity and fails on drift/escape."""
import json
from pathlib import Path
import tempfile
import unittest
from sync_local_packages import sync


class LocalPackageSyncTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='spira-local-package-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.source = self.root / 'author'
        self.destination = self.root / 'delivery'
        self.source.mkdir()
        (self.source / 'manifest.json').write_text(json.dumps({'gestures': ['recipe.json']}))
        (self.source / 'recipe.json').write_text('{"version":1}')

    def testCommittedDeliveryMatchesItsAuthorSource(self):
        repo = Path(__file__).resolve().parents[2]
        self.assertTrue(sync(repo / 'Packages/SpiraExtensionKit/Examples/CalDays',
                             repo / 'Spira/Resources/Extensions/caldays', check=True))

    def testFinderDeliveryMatchesItsSingleAuthorSource(self):
        repo = Path(__file__).resolve().parents[2]
        self.assertTrue(sync(repo / 'Packages/SpiraExtensionKit/Examples/FinderDial',
                             repo / 'Spira/Resources/Extensions/finder', check=True))

    def testAffinityDeliveryMatchesItsSingleAuthorSource(self):
        repo = Path(__file__).resolve().parents[2]
        self.assertTrue(sync(repo / 'Packages/SpiraExtensionKit/Examples/AffinityDial',
                             repo / 'Spira/Resources/Extensions/affinity', check=True))

    def testCheckIsReadOnlyAndExplicitSyncRepairsDrift(self):
        self.assertFalse(sync(self.source, self.destination, check=True))
        self.assertFalse(self.destination.exists())
        self.assertTrue(sync(self.source, self.destination))
        self.assertTrue(sync(self.source, self.destination, check=True))
        (self.source / 'recipe.json').write_text('{"version":2}')
        self.assertFalse(sync(self.source, self.destination, check=True))
        self.assertEqual((self.destination / 'recipe.json').read_text(), '{"version":1}')
        sync(self.source, self.destination)
        self.assertEqual((self.destination / 'recipe.json').read_text(), '{"version":2}')

    def testUnknownDestinationFilesArePreservedAndRejected(self):
        sync(self.source, self.destination)
        unknown = self.destination / 'unrelated.json'
        unknown.write_text('preserve')
        with self.assertRaises(ValueError):
            sync(self.source, self.destination)
        self.assertEqual(unknown.read_text(), 'preserve')

    def testTraversalAndDestinationSymlinksCannotWriteOutsidePackage(self):
        (self.source / 'manifest.json').write_text(json.dumps({'gestures': ['../private.json']}))
        with self.assertRaises(ValueError):
            sync(self.source, self.destination)
        self.assertFalse(self.destination.exists())
        (self.source / 'manifest.json').write_text(json.dumps({'gestures': ['recipe.json']}))
        self.destination.mkdir()
        outside = self.root / 'outside.json'
        outside.write_text('preserve')
        (self.destination / 'recipe.json').symlink_to(outside)
        with self.assertRaises(ValueError):
            sync(self.source, self.destination)
        self.assertEqual(outside.read_text(), 'preserve')
