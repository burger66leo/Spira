#!/usr/bin/env python3
"""Raycast authoring commands never launch the provider or modify live configuration."""
import json
from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]
LINK = "raycast://extensions/example/tools/run"


class RaycastCLIIntegration(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        subprocess.run([str(ROOT / "Tools/Extensions/spira"), "--help"], check=True, stdout=subprocess.DEVNULL)
        scratch = subprocess.check_output([str(ROOT / "dev"), "storage", "path", "sdk"], text=True).strip()
        path = subprocess.check_output(["swift", "build", "--package-path", str(ROOT / "Packages/SpiraExtensionKit"), "--scratch-path", scratch, "--show-bin-path"], text=True).strip()
        cls.binary = Path(path) / "spira"

    def invoke(self, *arguments, status=0):
        process = subprocess.run([str(self.binary), "raycast", *arguments, "--json"], capture_output=True, text=True)
        self.assertEqual(process.returncode, status, process.stdout + process.stderr)
        result = json.loads(process.stdout)
        self.assertEqual(result["ok"], status == 0)
        return result

    def test_inspect_returns_identity_without_claiming_completion(self):
        result = self.invoke("inspect", LINK)
        self.assertEqual((result["owner"], result["extensionName"], result["commandName"]), ("example", "tools", "run"))
        self.assertFalse(result["completionObservable"])

    def test_build_preserves_unknown_query_bytes_and_unspecified_options(self):
        source = LINK + "?opaque=hello%2fworld&fallbackText=old"
        result = self.invoke("build", source, "--launch-type", "background", "--arguments", '{"text":"中文 & +"}')
        self.assertIn("opaque=hello%2fworld", result["deeplink"])
        inspected = self.invoke("inspect", result["deeplink"])
        self.assertEqual(inspected["launchOptions"]["fallbackText"], "old")
        self.assertEqual(json.loads(inspected["launchOptions"]["argumentsJSON"]), {"text": "中文 & +"})

    def test_noop_build_is_lossless(self):
        source = LINK + "?x=a%2fb&x=c&fallbackText="
        self.assertEqual(self.invoke("build", source)["deeplink"], source)

    def test_invalid_json_and_duplicate_known_query_keys_fail(self):
        failure = self.invoke("build", LINK, "--arguments", "[]", status=1)
        self.assertEqual(failure["diagnostics"][0]["code"], "invalid_arguments_json")
        failure = self.invoke("inspect", LINK + "?launchType=background&launchType=userInitiated", status=1)
        self.assertEqual(failure["diagnostics"][0]["code"], "duplicate_query_option")

    def test_malformed_link_and_strict_options_fail(self):
        self.invoke("inspect", "raycast://wrong", status=1)
        self.invoke("inspect", LINK, "--launch-type", "background", status=2)
        self.invoke("build", LINK, "--unknown", status=2)
        self.invoke("build", LINK, "--json", status=2)
        self.invoke("build", LINK, "surplus", status=2)

    def test_removing_arguments_does_not_remove_context(self):
        source = self.invoke("build", LINK, "--arguments", '{"a":1}', "--context", '{"b":2}')["deeplink"]
        result = self.invoke("build", source, "--arguments", "")
        self.assertNotIn("argumentsJSON", result["launchOptions"])
        self.assertEqual(json.loads(result["launchOptions"]["contextJSON"]), {"b": 2})


if __name__ == "__main__":
    unittest.main()
