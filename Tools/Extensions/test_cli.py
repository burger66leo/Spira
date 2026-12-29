#!/usr/bin/env python3
"""End-to-end CLI checks; no app or user's extension repository is involved."""
import json
import os
import pty
from pathlib import Path
import subprocess
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[2]
PACKAGE = REPO / "Packages/SpiraExtensionKit"


class ExtensionCLIIntegration(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        override = os.environ.get("SPIRA_CLI_BINARY")
        if override:
            cls.binary = Path(override)
        else:
            subprocess.run([str(REPO / "Tools/Extensions/spira"), "--help"], check=True, stdout=subprocess.DEVNULL)
            scratch = subprocess.check_output([str(REPO / "dev"), "storage", "path", "sdk"], text=True).strip()
            output = subprocess.check_output(["swift", "build", "--package-path", str(PACKAGE), "--scratch-path", scratch, "--show-bin-path"], text=True)
            cls.binary = Path(output.strip()) / "spira"

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="spira-cli-")
        self.addCleanup(self.temp.cleanup)
        self.base = Path(self.temp.name).resolve()
        self.root = self.base / "repository"
        self.example = self.base / "example"
        self.invoke("init", self.example)

    def invoke(self, *args, status=0, identity=True):
        if args[0] == "init" and identity:
            scope = ["--app-bundle-id", "com.blackmagic-design.DaVinciResolve"] if "resolve-shuttle" in args else ["--universal"]
            args = (*args, "--name", "Window Halves", "--id", "com.example.window-halves", "--author", "Example", "--license", "MIT", *scope, "--non-interactive")
        process = subprocess.run([str(self.binary), "extension", *map(str, args), "--json"], capture_output=True, text=True)
        self.assertEqual(process.returncode, status, process.stdout + process.stderr)
        result = json.loads(process.stdout)
        self.assertEqual(result["ok"], status == 0)
        self.assertEqual(result["cliProtocolVersion"], 3)
        if status:
            self.assertTrue(result["diagnostics"])
            for diagnostic in result["diagnostics"]:
                self.assertEqual(set(diagnostic), {"code", "path", "message"})
        return result

    def query(self, *args, status=0):
        process = subprocess.run([str(self.binary), *args], cwd=self.base, capture_output=True, text=True)
        self.assertEqual(process.returncode, status, process.stdout + process.stderr)
        self.assertEqual(process.stderr, "", process.stderr)
        result = json.loads(process.stdout)
        self.assertEqual(result["ok"], status == 0)
        self.assertEqual(result["cliProtocolVersion"], 3)
        return result

    def test_init_required_flags_and_source_stability(self):
        folder = self.base / "missing"
        self.invoke("init", folder, "--non-interactive", status=2, identity=False)
        self.assertFalse(folder.exists())
        source = {str(p.relative_to(self.example)): p.read_bytes() for p in self.example.iterdir()}
        self.invoke("validate", self.example)
        self.invoke("pack", self.example, "--output", self.base / "stable.json")
        self.assertEqual(source, {str(p.relative_to(self.example)): p.read_bytes() for p in self.example.iterdir()})
        manifest = json.loads((self.example / "manifest.json").read_text())
        self.assertEqual(manifest["author"], "Example")
        self.assertEqual(manifest["scope"], {"kind": "universal"})

    def assert_pack_preserves_sources_on_rejection(self, source, output, files):
        before = {path: path.read_bytes() for path in files}
        result = self.invoke("pack", source, "--output", output, status=2)
        self.assertEqual(result["diagnostics"][0]["code"], "cli.output_overlaps_source")
        self.assertEqual(result["diagnostics"][0]["path"], "--output")
        self.assertEqual(before, {path: path.read_bytes() for path in files})
        self.invoke("validate", source)

    def test_pack_rejects_manifest_gesture_and_packed_input_outputs(self):
        manifest = self.example / "manifest.json"
        gesture = self.example / json.loads(manifest.read_text())["gestures"][0]
        packed = self.base / "packed.json"
        self.invoke("pack", self.example, "--output", packed)
        files = [manifest, gesture, packed]
        for output in [manifest, gesture, self.example / "unused" / ".." / "manifest.json"]:
            with self.subTest(output=output):
                self.assert_pack_preserves_sources_on_rejection(self.example, output, files)
        self.assert_pack_preserves_sources_on_rejection(packed, packed, files)

    def test_pack_protects_nested_registered_gestures(self):
        manifest = self.example / "manifest.json"
        value = json.loads(manifest.read_text())
        original = self.example / value["gestures"][0]
        nested = self.example / "gestures" / original.name
        nested.parent.mkdir(); original.rename(nested)
        value["gestures"] = [str(nested.relative_to(self.example))]
        manifest.write_text(json.dumps(value))
        self.assert_pack_preserves_sources_on_rejection(self.example, nested, [manifest, nested])

    def test_pack_rejects_source_symlink_hardlink_and_case_aliases(self):
        manifest = self.example / "manifest.json"
        gesture = self.example / json.loads(manifest.read_text())["gestures"][0]
        alias = self.base / "source-link.json"; alias.symlink_to(manifest)
        directory = self.base / "directory-link"; directory.symlink_to(self.example, target_is_directory=True)
        hardlink = self.base / "hardlink.json"; os.link(gesture, hardlink)
        outputs = [alias, directory / "manifest.json", directory / gesture.name, hardlink]
        case_alias = self.example / "MANIFEST.JSON"
        if case_alias.exists() and os.path.samefile(case_alias, manifest): outputs.append(case_alias)
        for output in outputs:
            with self.subTest(output=output):
                self.assert_pack_preserves_sources_on_rejection(self.example, output, [manifest, gesture])
        self.assertTrue(alias.is_symlink())
        self.assertTrue(directory.is_symlink())

    def test_pack_can_replace_a_separate_workspace_output(self):
        source = {p: p.read_bytes() for p in self.example.iterdir()}
        output = self.example / "package.json"; output.write_text("previous output")
        self.invoke("pack", self.example, "--output", output)
        self.invoke("validate", output)
        self.assertEqual(source, {p: p.read_bytes() for p in source})
        self.invoke("pack", output, "--output", self.base / "another-package.json")

    def test_api_mismatch_reports_the_current_format(self):
        manifest = self.example / "manifest.json"; value = json.loads(manifest.read_text())
        value["apiVersion"] = 16; manifest.write_text(json.dumps(value))
        result = self.invoke("validate", self.example, status=1)
        self.assertEqual(result["diagnostics"][0], {"code": "unsupported_api_version", "path": "manifest.apiVersion", "message": "Format 17 requires API 17."})

    def test_init_all_supported_kits_start_with_new_author_versions(self):
        for starter in ["window-halves", "volume", "resolve-shuttle", "calendar-days"]:
            with self.subTest(starter=starter):
                folder = self.base / ("kit-" + starter)
                self.invoke("init", folder, "--starter", starter, "--with-configuration")
                self.invoke("validate", folder)
                manifest = json.loads((folder / "manifest.json").read_text())
                self.assertEqual(manifest["version"], "1.0.0")
                self.assertNotIn("version", manifest["configurations"][0])
                self.assertEqual(manifest["configurations"][0]["id"], "workspace")
                self.assertNotIn("Finder", manifest["configurations"][0]["title"]["en"])
                template = json.loads((folder / manifest["gestures"][0]).read_text())
                self.assertNotIn("version", template)
                self.assertEqual(template["type"], "edge")
                self.assertNotIn("operationIDs", template)

    def test_independent_dial_and_optional_arrangement(self):
        for arrangement in (False, True):
            folder = self.base / ("dial-arranged" if arrangement else "dial")
            flags = ["--with-configuration"] if arrangement else []
            self.invoke("init", folder, "--starter", "window-dial", *flags)
            package = self.invoke("validate", folder)["package"]
            gesture = package["gestures"][0]
            self.assertEqual(gesture["type"], "dial")
            self.assertEqual(gesture["definition"]["operationIDs"], [x["id"] for x in package["manifest"]["operations"]])
            self.assertEqual(bool(package["manifest"].get("configurations")), arrangement)
            if arrangement:
                self.assertEqual(package["manifest"]["configurations"][0]["dialGestureID"], gesture["id"])
                self.assertEqual(package["manifest"]["configurations"][0]["edges"], [])
            self.invoke("pack", folder, "--output", self.base / (folder.name + ".json"))

    def test_resolve_scope_is_automatic_and_rejects_additional_apps(self):
        flags = ["--starter", "resolve-shuttle", "--name", "Resolve", "--id", "org.example.resolve", "--author", "Example", "--license", "MIT", "--non-interactive"]
        folder = self.base / "auto-resolve"
        self.invoke("init", folder, *flags, identity=False)
        self.assertEqual(json.loads((folder / "manifest.json").read_text())["scope"]["bundleIdentifiers"], ["com.blackmagic-design.DaVinciResolve"])
        other = self.base / "other-resolve"
        self.invoke("init", other, *flags, "--app-bundle-id", "com.blackmagic-design.DaVinciResolve", "--app-bundle-id", "org.example.Other", identity=False, status=2)
        self.assertFalse(other.exists())

    def test_set_icon_patches_one_file_preserves_release_color_and_rejects_bad_inputs(self):
        source = json.loads((PACKAGE / "Examples/CustomIcons/manifest.json").read_text())
        icon = next(x["icon"] for x in source["operations"] if isinstance(x.get("icon"), dict))
        image = self.base / "icon.svg"; image.write_text(icon["source"])
        manifest_path = self.example / "manifest.json"
        manifest = json.loads(manifest_path.read_text()); manifest["palette"] = {"foreground": "#FFFFFF", "background": "#503080"}; manifest_path.write_text(json.dumps(manifest))
        for target, selected in [("package", "manifest.json"), ("operation:left", "manifest.json"), ("gesture:window-halves", "window-halves.json")]:
            before = {p.name: p.read_bytes() for p in self.example.iterdir()}
            self.invoke("set-icon", self.example, "--target", target, "--file", image)
            after = {p.name: p.read_bytes() for p in self.example.iterdir()}
            self.assertTrue(all(after[k] == v for k, v in before.items() if k != selected))
            package = self.invoke("validate", self.example)["package"]
            self.assertEqual(package["manifest"]["version"], "1.0.0")
            self.assertEqual(package["manifest"]["palette"], {"foreground": "#FFFFFF", "background": "#503080"})
        self.invoke("set-icon", self.example, "--target", "package", "--symbol", "star.fill")
        self.invoke("set-icon", self.example, "--target", "package", "--file", image, "--symbol", "star.fill", status=2)
        self.invoke("set-icon", self.example, "--target", "package", "--file", image, "--rendering", "template", status=2)
        import base64
        frozen = json.loads((PACKAGE / "Tests/PublicAuthorSDKTests/Fixtures/format-15-prepublic.json").read_text())
        legacy = self.base / "legacy-valid.png"
        legacy.write_bytes(base64.b64decode(frozen["manifest"]["operations"][0]["appearance"]["icon"]["data"]))
        svg = self.base / "invalid.svg"; svg.write_text("<svg/>")
        linked = self.base / "linked.png"; linked.symlink_to(image)
        oversized = self.base / "large.png"; oversized.write_bytes(b"x" * 131073)
        before = {p.name: p.read_bytes() for p in self.example.iterdir()}
        for file in [svg, linked, oversized, legacy, self.base / "missing.png"]:
            self.invoke("set-icon", self.example, "--target", "package", "--file", file, status=1)
            self.assertEqual(before, {p.name: p.read_bytes() for p in self.example.iterdir()})
        self.invoke("set-icon", self.example, "--target", "gesture:missing", "--file", image, status=2)
        linked_workspace = self.base / "linked-workspace"; linked_workspace.symlink_to(self.example, target_is_directory=True)
        self.invoke("set-icon", linked_workspace, "--target", "package", "--file", image, status=1)
        self.assertEqual(before, {p.name: p.read_bytes() for p in self.example.iterdir()})

    def test_init_terminal_prompts_keep_json_on_stdout(self):
        folder = self.base / "terminal"
        master, slave = pty.openpty()
        try:
            process = subprocess.Popen([str(self.binary), "extension", "init", str(folder), "--json"],
                                       stdin=slave, stderr=slave, stdout=subprocess.PIPE, text=True)
            os.write(master, b"\nWindow Halves\ncom.example.window-halves\nExample\nMIT\nuniversal\nno\n")
            output, _ = process.communicate(timeout=10)
            self.assertEqual(process.returncode, 0, output)
            result = json.loads(output)
            self.assertEqual(result["files"], ["manifest.json", "window-halves.json"])
            self.assertEqual(set(result["fileRoles"]), set(result["files"]))
            self.assertTrue(all(result["fileRoles"].values()))
            self.assertEqual((folder / "manifest.json").read_bytes(), (self.example / "manifest.json").read_bytes())
            self.assertEqual((folder / "window-halves.json").read_bytes(), (self.example / "window-halves.json").read_bytes())
        finally:
            if process.poll() is None:
                process.kill()
                process.wait(timeout=5)
            os.close(master)
            os.close(slave)

    def test_init_terminal_eof_and_noninteractive_create_nothing(self):
        for noninteractive in (False, True):
            folder = self.base / ("eof" if not noninteractive else "no-prompts")
            master, slave = pty.openpty()
            try:
                args = [str(self.binary), "extension", "init", str(folder), "--json"]
                if noninteractive:
                    args.append("--non-interactive")
                process = subprocess.Popen(args, stdin=slave, stderr=slave, stdout=subprocess.PIPE, text=True)
                if not noninteractive:
                    os.write(master, b"\x04")
                output, _ = process.communicate(timeout=10)
                self.assertEqual(process.returncode, 2, output)
                self.assertFalse(json.loads(output)["ok"])
                self.assertFalse(folder.exists())
            finally:
                if process.poll() is None:
                    process.kill()
                    process.wait(timeout=5)
                os.close(master)
                os.close(slave)

    def test_init_rejects_conflicting_scope_and_unconfigured_kit(self):
        for flags in (["--starter", "resolve-shuttle", "--universal"],
                      ["--starter", "raycast-command", "--with-configuration", "--universal"]):
            folder = self.base / flags[1]
            self.invoke("init", folder, *flags, "--name", "Test", "--id", "org.example.test",
                        "--author", "Example", "--license", "MIT", "--non-interactive", status=2, identity=False)
            self.assertFalse(folder.exists())

    def test_author_version_reports_candidate_separately_from_host_requirements(self):
        version = self.query("version", "--json")
        self.assertEqual(version, self.query("--version", "--json"))
        self.assertEqual(version["sdkVersion"], "1.0.0")
        self.assertEqual(version["sdkReleaseStatus"], "unpublished")
        self.assertEqual(version["minimumHostVersion"], "27.4.0")
        self.assertEqual(version["packageVersions"], [17])
        self.assertIn(version["buildFlavor"], ["development-checkout", "author-source"])
        human = subprocess.run([str(self.binary), "--version"], capture_output=True, text=True)
        self.assertEqual(human.returncode, 0)
        self.assertIn("unpublished", human.stdout)
        self.assertNotIn("ok", human.stdout)

    def test_capabilities_are_read_only_and_separate_public_authoring_from_app_control(self):
        # A malformed package in the working directory must not affect tool discovery.
        (self.base / "manifest.json").write_text("not JSON")
        before = sorted(str(path.relative_to(self.base)) for path in self.base.rglob("*"))
        result = self.query("capabilities", "--json")
        self.assertEqual(result["surface"], "authoring")
        expected_integration = dict.fromkeys(["launch", "import", "apply", "liveControl"], False)
        expected_integration['liveControl'] = result['buildFlavor'] == 'development-checkout'
        self.assertEqual(result["appIntegration"], expected_integration)
        commands = {item["name"]: item for item in result["commands"]}
        self.assertEqual(set(commands), {"version", "capabilities", *["extension." + name for name in ["init", "validate", "check-local", "pack", "schema", "set-icon"]]})
        self.assertEqual(commands["extension.pack"]["requiredOptions"], ["--output"])
        self.assertEqual(commands["extension.pack"]["optionArguments"]["--output"], "FILE")
        self.assertEqual(commands["extension.init"]["arguments"], ["PATH"])
        self.assertEqual(commands["extension.init"]["noninteractiveRequiredOptions"], ["--name", "--id", "--author", "--license"])
        self.assertEqual(commands["extension.init"]["scopeOptions"], ["--universal", "--app-bundle-id"])
        self.assertEqual(commands["extension.validate"]["scope"], "readOnly")
        self.assertTrue(all(item["scope"] != "offlineRepository" for item in commands.values()))
        self.assertEqual(result["starters"], ["window-halves", "window-dial", "volume", "resolve-shuttle", "calendar-days", "raycast-command"])
        self.assertEqual(set(result["starterDescriptions"]), set(result["starters"]))
        self.assertTrue(all(result["starterDescriptions"].values()))
        self.assertTrue(result["capabilities"])
        self.assertNotIn("actions", result)
        if result['buildFlavor'] == 'author-source':
            self.assertNotIn("configurationCommands", result)
            self.assertNotIn("batchOperations", result)
            self.assertEqual(result["agentQuickstart"], ["spira version --json", "spira capabilities --json", "spira extension schema --json"])
        else:
            self.assertIn("configurationCommands", result)
            self.assertIn("batchOperations", result)
            self.assertIn("spira config schema --json", result["agentQuickstart"])
        self.assertTrue(all("eligibleSurfaces" in item for item in result["capabilities"]))
        self.assertEqual(before, sorted(str(path.relative_to(self.base)) for path in self.base.rglob("*")))
        self.assertFalse(self.root.exists())
        help_text = subprocess.check_output([str(self.binary), "extension", "--help"], text=True)
        for name in commands:
            if name.startswith("extension."):
                self.assertIn(name.split(".")[1], help_text)

    def test_author_queries_reject_unknown_options_operands_and_duplicate_flags(self):
        for command in ["version", "--version", "capabilities"]:
            for invalid in [["--json", "--json"], ["extra", "--json"], ["--root", str(self.root), "--json"], ["--wat", "--json"]]:
                with self.subTest(command=command, invalid=invalid):
                    failure = self.query(command, *invalid, status=2)
                    self.assertTrue(failure["diagnostics"][0]["code"].startswith("cli."))
                    self.assertEqual(set(failure["diagnostics"][0]), {"code", "path", "message"})

    def edit_template(self, change):
        path = self.example / "window-halves.json"
        template = json.loads(path.read_text())
        change(template)
        path.write_text(json.dumps(template))

    def test_calendar_scaffold_validates_and_packs_without_changing_preferences(self):
        folder = self.base / "calendar"
        archive = self.base / "calendar.json"
        self.invoke("init", folder, "--starter", "calendar-days")
        self.invoke("validate", folder)
        self.invoke("pack", folder, "--output", archive)
        package = json.loads(archive.read_text())
        self.assertEqual([operation["configuration"]["arguments"][-1] for operation in package["manifest"]["operations"]], ["2", "3", "4", "5", "6", "7"])

    def test_resolve_shuttle_scaffold_validates_and_packs(self):
        folder = self.base / "resolve-shuttle"
        archive = self.base / "resolve-shuttle.json"
        self.invoke("init", folder, "--starter", "resolve-shuttle")
        self.invoke("validate", folder)
        self.invoke("pack", folder, "--output", archive)
        self.assertTrue(archive.is_file())

    def test_volume_scaffold_validates_and_packs(self):
        folder = self.base / "volume"
        archive = self.base / "volume.spiraextension"
        self.invoke("init", folder, "--starter", "volume")
        self.invoke("validate", folder)
        self.invoke("pack", folder, "--output", archive)
        self.assertTrue(archive.is_file())

    def test_local_command_scaffold_is_unavailable(self):
        folder = self.base / "local-command"
        result = self.invoke("init", folder, "--starter", "local-command", status=2)
        self.assertEqual(result["diagnostics"][0]["code"], "cli.invalid_starter")
        self.assertFalse(folder.exists())


    def test_app_configuration_is_an_explicit_optional_scaffold(self):
        folder = self.base / "app-configuration"
        self.invoke("init", folder, "--with-configuration")
        package = self.invoke("validate", folder)["package"]
        kit = package["manifest"]["configurations"][0]
        self.assertNotIn("target", kit)
        self.assertEqual(kit["edges"], [{"region": "top", "gestureID": package["gestures"][0]["id"]}])
        self.assertNotIn("dialGestureID", kit)
        self.invoke("pack", folder, "--output", self.base / "app.json")
        self.assertEqual(self.invoke("validate", self.base / "app.json")["package"], package)

    def test_portable_round_trip_preserves_authored_content(self):
        original = self.invoke("validate", self.example)["package"]
        self.assertEqual(original["manifest"]["formatVersion"], 17)
        self.assertNotIn("operationIDs", original["gestures"][0])
        packed = self.base / "portable.json"
        self.invoke("pack", self.example, "--output", packed)
        self.assertEqual(self.invoke("validate", packed)["package"], original)
        self.assertFalse(self.root.exists())

    def test_svg_package_pack_preserves_embedded_image(self):
        source = PACKAGE / "Examples/CustomIcons"
        original = self.invoke("validate", source)["package"]
        packed = self.base / "images.json"
        self.invoke("pack", source, "--output", packed)
        self.assertEqual(self.invoke("validate", packed)["package"], original)
        self.assertEqual(json.loads(packed.read_text())["manifest"]["operations"][0]["icon"], original["manifest"]["operations"][0]["icon"])

    def test_finder_dial_package_is_portable_and_only_places_five_finder_items(self):
        source = PACKAGE / "Examples/FinderDial"
        original = self.invoke("validate", source)["package"]
        manifest = original["manifest"]
        gesture, = original["gestures"]
        self.assertNotIn("configurations", manifest)
        self.assertEqual(gesture["type"], "dial")
        kit = gesture["definition"]
        self.assertEqual(manifest["scope"], {"kind": "applications", "bundleIdentifiers": ["com.apple.finder"]})
        self.assertNotIn("target", kit)
        self.assertEqual(kit.get("edges", []), [])
        self.assertEqual(kit["operationIDs"], ["back", "forward", "open-terminal", "copy-path", "parent"])
        self.invoke("check-local", source)
        packed = self.base / "finder.json"
        self.invoke("pack", source, "--output", packed)
        self.assertEqual(self.invoke("validate", packed)["package"], original)
        self.assertFalse(self.root.exists())

    def test_affinity_dial_is_five_fixed_shortcuts_with_localized_titles(self):
        source = PACKAGE / "Examples/AffinityDial"
        package = self.invoke("validate", source)["package"]
        manifest = package["manifest"]
        gesture, = package["gestures"]
        self.assertNotIn("configurations", manifest)
        self.assertEqual(gesture["type"], "dial")
        kit = gesture["definition"]
        self.assertEqual(manifest["scope"], {"kind": "applications", "bundleIdentifiers": ["com.canva.affinity"]})
        self.assertNotIn("target", kit)
        self.assertNotIn("edges", kit)
        self.assertEqual(kit["operationIDs"], ["studio-1", "studio-2", "studio-3", "move", "tool-u"])
        shortcuts = [op["configuration"]["shortcut"] for op in manifest["operations"]]
        self.assertEqual([x["keyCode"] for x in shortcuts], [122, 120, 99, 9, 32])
        self.assertEqual([x["display"] for x in shortcuts], ["F1", "F2", "F3", "V", "U"])
        self.assertTrue(all(x["modifiers"] == [] for x in shortcuts))
        for op in manifest["operations"]:
            self.assertEqual(op["configuration"]["type"], "keyboardShortcut")
            self.assertTrue(op["isEnabled"])
            self.assertEqual(set(op["title"]), {"en", "zh-Hant", "zh-Hans", "ja", "fr", "it", "de", "es"})
        self.invoke("check-local", source)
        packed = self.base / "affinity.json"
        self.invoke("pack", source, "--output", packed)
        self.assertEqual(self.invoke("validate", packed)["package"], package)
        self.assertFalse(self.root.exists())

    def test_finder_terminal_selection_rules_and_shell_quoting(self):
        manifest = json.loads((PACKAGE / "Examples/FinderDial/manifest.json").read_text())
        operation = next(x for x in manifest["operations"] if x["id"] == "open-terminal")
        script = operation["configuration"]["arguments"][1]
        source = self.base / "terminal.applescript"
        source.write_text(script)
        compiled = self.base / "terminal.scpt"
        subprocess.run(["/usr/bin/osacompile", "-o", str(compiled), str(source)], check=True, capture_output=True)
        # Call the production resolver directly: no Finder/Terminal or Automation access.
        folder = self.base / "空白 O'Brian $(touch SHOULD_NOT_EXIST)"
        folder.mkdir()
        file = folder / "a file.txt"
        file.write_text("fixture")
        def resolve(items, current=None):
            aliases = ", ".join("(POSIX file " + json.dumps(str(x), ensure_ascii=False) + " as alias)" for x in items)
            target = "missing value" if current is None else "(POSIX file " + json.dumps(str(current), ensure_ascii=False) + " as alias)"
            program = "set resolver to load script POSIX file " + json.dumps(str(compiled)) + "\nreturn resolver's directoryForSelection({" + aliases + "}, " + target + ")"
            return subprocess.run(["/usr/bin/osascript", "-e", program], capture_output=True, text=True, cwd=self.base)
        for items, current in [([folder], None), ([file], None), ([], folder)]:
            result = resolve(items, current)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(Path(result.stdout.strip()), folder)
        for items, current, message in [([file, folder], None, "Select just one"), ([], None, "Open a Finder folder")]:
            result = resolve(items, current)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(message, result.stderr)
        self.assertFalse((self.base / "SHOULD_NOT_EXIST").exists())

    def test_raycast_scaffold_and_bound_example_need_no_provider_package(self):
        folder = self.base / "raycast"
        self.invoke("init", folder, "--starter", "raycast-command")
        package = self.invoke("validate", folder)["package"]
        self.assertEqual(package["gestures"], [])
        action, = package["manifest"]["operations"]
        self.assertFalse(action["isEnabled"])
        self.assertEqual(action["configuration"], {"type": "raycastCommand", "needsLocalSetup": True})
        source = PACKAGE / "Examples/RaycastFileSearch"
        bound = self.invoke("validate", source)["package"]
        self.assertEqual(len(bound["manifest"]["operations"]), 2)
        self.assertEqual(bound["manifest"]["operations"][1]["configuration"]["deeplink"], "raycast://extensions/raycast/file-search/search-files?fallbackText=Spira")
        packed = self.base / "raycast.json"
        self.invoke("pack", source, "--output", packed)
        self.assertEqual(self.invoke("validate", packed)["package"], bound)
        self.assertFalse(self.root.exists())

    def test_pack_without_install(self):
        packed = self.base / "packed.json"
        self.invoke("pack", self.example, "--output", packed)
        self.assertEqual(self.invoke("validate", packed)["package"], self.invoke("validate", self.example)["package"])
        self.assertFalse(self.root.exists())

    def test_offline_repository_commands_and_root_are_rejected(self):
        for name in ["install", "list", "remove", "export", "catalog"]:
            self.invoke(name, status=2)
        self.invoke("validate", self.example, "--root", self.root, status=2)
        self.assertFalse(self.root.exists())

    def test_invalid_packages_leave_repository_untouched(self):
        self.edit_template(lambda template: template["definition"]["interaction"]["stages"][0].update(positiveActionID="missing"))
        self.invoke("validate", self.example, status=1)
        self.invoke("validate", self.example, status=1)
        self.assertFalse(self.root.exists())
        (self.example / "manifest.json").write_text("{broken")
        self.invoke("validate", self.example, status=1)

    def test_path_traversal_and_symlinks(self):
        manifest_path = self.example / "manifest.json"
        manifest = json.loads(manifest_path.read_text())
        manifest["gestures"] = ["../outside.json"]
        manifest_path.write_text(json.dumps(manifest))
        self.invoke("validate", self.example, status=1)
        manifest["gestures"] = ["window-halves.json"]
        manifest_path.write_text(json.dumps(manifest))
        template_path = self.example / "window-halves.json"
        outside = self.base / "outside.json"
        template_path.rename(outside)
        template_path.symlink_to(outside)
        self.invoke("validate", self.example, status=1)

    def test_unsupported_execution_and_unknown_fields(self):
        path = self.example / "manifest.json"
        manifest = json.loads(path.read_text())
        manifest["operations"][0]["configuration"] = {"type": "shell", "command": "echo unsafe"}
        path.write_text(json.dumps(manifest))
        failure = self.invoke("validate", self.example, status=1)
        self.assertEqual(failure["diagnostics"][0]["code"], "unsupported_action")

    def test_unknown_package_fields_fail(self):
        self.edit_template(lambda template: template.update(executable="run.sh"))
        failure = self.invoke("validate", self.example, status=1)
        self.assertEqual(failure["diagnostics"][0]["code"], "unknown_field")
        self.assertEqual(failure["diagnostics"][0]["path"], "executable")

    def test_repository_schema_discovery(self):
        schemas = self.invoke("schema")["schemas"]
        self.assertTrue({"extension-manifest.schema.json", "extension-gesture.schema.json", "extension-package.schema.json"}.issubset(schemas))

    def test_strict_arguments(self):
        for args in [("list", "extra"), ("list", "--replace"), ("list", "--output", "file"), ("validate",), ("install", self.example, "--typo"), ("export", "com.example.window-halves"), ("list", "--json"), ("list", "--root"), ("unknown",)]:
            with self.subTest(args=args):
                self.invoke(*args, status=2)

    def test_missing_package_and_destination_errors(self):
        self.invoke("init", self.example, status=1)
        self.invoke("validate", self.base / "missing", status=1)
        self.invoke("pack", self.example, "--output", self.base / "missing-dir/output.json", status=1)

    def test_schemas_explicit_and_unavailable(self):
        self.assertEqual(self.invoke("schema", "--schema-dir", self.base / "missing", status=1)["diagnostics"][0]["code"], "cli.schema_unavailable")
        schemas = self.base / "schemas"
        schemas.mkdir()
        schema = {"$schema": "https://json-schema.org/draft/2020-12/schema", "type": "object"}
        (schemas / "example.schema.json").write_text(json.dumps(schema))
        self.assertEqual(self.invoke("schema", "--schema-dir", schemas)["schemas"], {"example.schema.json": schema})
        (schemas / "broken.json").write_text("{}")
        self.assertEqual(self.invoke("schema", "--schema-dir", schemas, status=1)["diagnostics"][0]["code"], "cli.invalid_schema")

    def test_global_options_before_subcommand(self):
        process = subprocess.run([str(self.binary), "extension", "--json", "validate", str(self.example)], capture_output=True, text=True)
        self.assertEqual(process.returncode, 0, process.stderr)
        self.assertTrue(json.loads(process.stdout)["ok"])


if __name__ == "__main__":
    unittest.main()
