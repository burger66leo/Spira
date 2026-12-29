"""Spira retains its recipe and owner-build v1 boundary; shared runtime owns handoff."""
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, patch
import build_mac


class MacBuildHandoffTests(unittest.TestCase):
    def test_plain_build_does_not_install_launch_or_query(self):
        compiler=Mock()
        with patch.dict(os.environ,{},clear=True),patch.object(build_mac,'load_compiler',return_value=compiler):
            build_mac.build('/owned/cache')
        command=compiler.run.call_args.args[0]
        self.assertEqual(command[-1],'build')
        self.assertEqual(command[command.index('-configuration')+1],'Debug')
        self.assertNotIn('CODE_SIGNING_ALLOWED=NO',command)
        compiler.owner_build.assert_not_called()

    def test_runner_handoff_keeps_token_target_configuration_and_public_contract(self):
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory).resolve()
            request=dict(schemaVersion=1,token='job',project=str(build_mac.ROOT/'Spira.xcodeproj'),scheme='Spira',
                configuration='Release',destination=dict(platform='macOS'),artifactDirectory=str(root))
            source=root/'request.json';source.write_text(json.dumps(request))
            compiler=Mock()
            with patch.dict(os.environ,APPLE_RUNNER_BUILD_REQUEST=str(source)),patch.object(build_mac,'load_compiler',return_value=compiler):
                build_mac.build('/owned/cache')
            file,command=compiler.owner_build.call_args.args
            normalized=json.loads(file.read_text())
            self.assertEqual(normalized['token'],'job')
            self.assertEqual(normalized['targetName'],'Spira')
            self.assertEqual(normalized['configuration'],'Release')
            self.assertEqual(normalized['destination']['spec'],'platform=macOS,arch=arm64')
            self.assertEqual(command[command.index('-derivedDataPath')+1],'/owned/cache')
            compiler.run.assert_not_called()

    def test_unsupported_request_fails_before_compiler(self):
        with tempfile.TemporaryDirectory() as directory:
            source=Path(directory)/'request.json';source.write_text('{"schemaVersion":99}')
            with patch.dict(os.environ,APPLE_RUNNER_BUILD_REQUEST=str(source)),patch.object(build_mac,'load_compiler') as compiler:
                with self.assertRaisesRegex(RuntimeError,'Unsupported'):build_mac.build('/cache')
                compiler.assert_not_called()
