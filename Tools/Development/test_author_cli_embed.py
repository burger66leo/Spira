"""Incremental bundle copies retain no retired author resources or stale executable."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT=Path(__file__).resolve().parents[2]

class AuthorCLIEmbedTests(unittest.TestCase):
    def test_incremental_embed_replaces_owned_resources(self):
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder);products=root/'products';products.mkdir()
            (products/'spira').write_bytes(b'current executable')
            contents=root/'output/Spira.app/Contents'
            schemas=contents/'Resources/CLI/Schemas';schemas.mkdir(parents=True)
            (schemas/'retired.schema.json').write_text('old')
            helpers=contents/'Helpers';helpers.mkdir()
            (helpers/'spira').write_bytes(b'old executable')
            result=subprocess.run(['bash',str(ROOT/'Tools/Development/embed_author_cli.sh')],
                env={**os.environ,'SRCROOT':str(ROOT),'TARGET_BUILD_DIR':str(root/'output'),
                     'CONTENTS_FOLDER_PATH':'Spira.app/Contents','BUILT_PRODUCTS_DIR':str(products)},capture_output=True)
            self.assertEqual(result.returncode,0,result.stderr)
            self.assertEqual((helpers/'spira').read_bytes(),b'current executable')
            self.assertEqual({p.name for p in schemas.iterdir()},
                {'extension-manifest.schema.json','extension-gesture.schema.json','extension-package.schema.json'})
            self.assertEqual((contents/'Resources/CLI/LICENSE').read_bytes(),(ROOT/'Packages/SpiraExtensionKit/LICENSE').read_bytes())
