import Foundation
import XCTest
import SpiraExtensionKit
import SpiraExtensionIO

/// Public consumer tests: no @testable imports and no native checkout fixtures.
final class PublicAuthorSDKTests: XCTestCase {
    private func golden() throws -> ExtensionPackage {
        let url = try XCTUnwrap(Bundle.module.resourceURL?.appendingPathComponent("Fixtures/Current.json"))
        return try ExtensionPackageLoader.load(from: url)
    }
    private func codes(_ package: ExtensionPackage) -> Set<String> { Set(ExtensionPackageValidator.validate(package).map(\.code)) }
    private func temporary() throws -> URL {
        let url = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
    func testPackageMetadataUsesOneLanguageFallbackAndOptionalSummary() throws {
        var package = try golden()
        package.manifest.title = ["en": "Calendar views", "zh-Hant": "日曆檢視"]
        package.manifest.summary = ["en": "Switch calendar days.", "zh-Hant": "切換日曆天數。"]
        XCTAssertEqual(package.manifest.localizedTitle(locale: "zh_Hant_TW"), "日曆檢視")
        XCTAssertEqual(package.manifest.localizedSummary(locale: "zh-Hant"), "切換日曆天數。")
        XCTAssertEqual(package.manifest.localizedTitle(locale: "ja-JP"), "Calendar views")
        XCTAssertEqual(package.manifest.localizedSummary(locale: "ja"), "Switch calendar days.")
        XCTAssertEqual(try JSONDecoder().decode(ExtensionPackage.self, from: JSONEncoder().encode(package)), package)
        package.manifest.summary = nil
        let wire = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(package.manifest)) as? [String: Any])
        XCTAssertNil(wire["summary"]); XCTAssertNil(wire["name"])
        XCTAssertEqual(package.manifest.localizedSummary(locale: "en"), "")
        package.manifest.title = ["zh-Hant": "日曆檢視"]
        XCTAssertTrue(codes(package).contains("missing_english"))
        package = try golden(); package.manifest.summary = [:]
        XCTAssertTrue(codes(package).contains("missing_english"))
        package.manifest.summary = ["en": "Summary", "ja": " "]
        XCTAssertTrue(codes(package).contains("empty_translation"))
        var metadata = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(package.manifest)) as? [String: Any])
        metadata["name"] = "Old name"
        XCTAssertThrowsError(try JSONDecoder().decode(ExtensionManifest.self, from: JSONSerialization.data(withJSONObject: metadata)))
        metadata.removeValue(forKey: "name"); metadata["summary"] = NSNull()
        XCTAssertThrowsError(try JSONDecoder().decode(ExtensionManifest.self, from: JSONSerialization.data(withJSONObject: metadata)))
    }

    func testDirectLocalCommandHasStrictPayloadAndPreservesExactArguments() throws {
        let action = ExtensionActionConfiguration.localCommand(executable: "/usr/bin/printf", arguments: ["%s", "two words", "$(literal)", ""])
        XCTAssertTrue(action.diagnostics().isEmpty)
        XCTAssertEqual(try JSONDecoder().decode(ExtensionActionConfiguration.self, from: JSONEncoder().encode(action)), action)
        for value in [ExtensionActionConfiguration.localCommand(executable: "relative", arguments: []),
                      .localCommand(executable: "/bin/tool", arguments: Array(repeating: "x", count: 65)),
                      .localCommand(executable: "/bin/tool", arguments: [String(repeating: "x", count: 4097)]),
                      .localCommand(executable: "/bin/tool", arguments: ["a\0b"])] {
            XCTAssertFalse(value.diagnostics().isEmpty)
        }
        for source in [#"{"type":"localCommand","executable":"/bin/tool","arguments":null}"#,
                       #"{"type":"localCommand","executable":"/bin/tool","arguments":[],"environment":{}}"#] {
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionActionConfiguration.self, from: Data(source.utf8)))
        }
        var package = try golden()
        package.manifest.operations[0].configuration = action
        XCTAssertTrue(ExtensionPackageValidator.validate(package).isEmpty)
    }

    func testLocalDependencyPreflightChecksDeclaredFilesWithoutRunningCommands() throws {
        let root = try temporary()
        let input = root.appendingPathComponent("input file.txt")
        try Data("fixture".utf8).write(to: input)
        let output = root.appendingPathComponent("future-output.txt").path
        let command = ExtensionActionConfiguration.localCommand(executable: "/usr/bin/printf", arguments: [input.path, output], requiredFiles: [input.path])
        XCTAssertTrue(command.diagnostics().isEmpty)
        XCTAssertEqual(try JSONDecoder().decode(ExtensionActionConfiguration.self, from: JSONEncoder().encode(command)), command)
        let available = LocalCommandDependencies.inspect([command, command])
        XCTAssertEqual(available.count, 2)
        XCTAssertTrue(available.allSatisfy(\.isAvailable))
        XCTAssertFalse(FileManager.default.fileExists(atPath: output))
        try FileManager.default.removeItem(at: input)
        XCTAssertEqual(LocalCommandDependencies.inspect([command]).filter { !$0.isAvailable }.map(\.path), [input.path])
        XCTAssertFalse(ExtensionActionConfiguration.localCommand(executable: "/usr/bin/printf", arguments: [], requiredFiles: ["relative"]).diagnostics().isEmpty)
        let nonExecutable = root.appendingPathComponent("not-executable")
        try Data().write(to: nonExecutable)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: nonExecutable.path)
        XCTAssertFalse(try XCTUnwrap(LocalCommandDependencies.inspect([.localCommand(executable: nonExecutable.path, arguments: [])]).first).isAvailable)
    }

    func testCurrentArtifactLoadsWithoutNativeRepository() throws {
        let package = try golden()
        XCTAssertTrue(codes(package).isEmpty)
        XCTAssertEqual(package.manifest.formatVersion, 17)
        XCTAssertEqual(package.manifest.apiVersion, 17)
        XCTAssertEqual(package.manifest.minimumHostVersion, AuthoringCompatibility.minimumHostVersion)
        XCTAssertEqual(package.manifest.configurations[0].edges[0].gestureID, package.gestures[0].id)
        XCTAssertEqual(package.gestures[package.gestures.count - 1].dial.operationIDs, ["left", "right"])
        XCTAssertEqual(try JSONDecoder().decode(ExtensionPackage.self, from: JSONEncoder().encode(package)), package)
    }
    func testPortableFileRoundTripsCompositionAndMinimumHost() throws {
        let package = try golden()
        let root = try temporary()
        let file = root.appendingPathComponent("package.json")
        try JSONEncoder().encode(package).write(to: file)
        XCTAssertEqual(try ExtensionPackageLoader.load(from: file), package)
    }
    func testHostVersionRejectionIsExplicitWithoutFallback() throws {
        let package = try golden()
        XCTAssertTrue(AuthoringCompatibility.diagnostics(package, hostVersion: AuthoringCompatibility.minimumHostVersion).isEmpty)
        XCTAssertTrue(AuthoringCompatibility.diagnostics(package, hostVersion: "28.0.0").isEmpty)
        for host in ["26.0.0", "27.0.0-beta.1", "invalid"] {
            XCTAssertEqual(AuthoringCompatibility.diagnostics(package, hostVersion: host).map(\.code), ["host_version_required"])
        }
        var invalid = package; invalid.manifest.minimumHostVersion = "0.0.0"
        XCTAssertTrue(codes(invalid).contains("invalid_host_version"))
    }
    func testCompositionRejectsMissingDuplicateAndWrongAxisEdges() throws {
        var package = try golden()
        package.manifest.configurations[0].edges[0].gestureID = "missing"
        XCTAssertTrue(codes(package).contains("missing_configuration_gesture"))
        package = try golden(); package.manifest.configurations[0].edges[0].region = "left"
        XCTAssertTrue(codes(package).contains("configuration.axis_mismatch"))
        package = try golden(); package.manifest.configurations[0].edges.append(package.manifest.configurations[0].edges[0])
        XCTAssertTrue(codes(package).contains("invalid_configuration_edges"))
        package = try golden(); package.manifest.configurations[0].edges[0].region = "center"
        XCTAssertTrue(codes(package).contains("invalid_configuration_edge"))
        package = try golden(); package.manifest.configurations.append(package.manifest.configurations[0])
        XCTAssertTrue(codes(package).contains("duplicate_configuration_id"))
    }
    func testDialRejectsScalarDisabledAndUnconfiguredActions() throws {
        var package = try golden()
        package.manifest.operations[0].configuration = .volume
        XCTAssertTrue(codes(package).contains("capability_mismatch"))
        package = try golden(); package.manifest.operations[0].isEnabled = false
        XCTAssertTrue(codes(package).contains("disabled_action_reference"))
        package = try golden(); package.manifest.operations[0].configuration = .needsLocalSetup("raycastCommand")
        XCTAssertTrue(codes(package).contains("disabled_action_reference"))
        package = try golden(); package.gestures[package.gestures.count - 1].dial.operationIDs = ["left", "left"]
        XCTAssertTrue(codes(package).contains("invalid_dial"))
    }
    func testUnknownAndNullCompositionFieldsAreNeverIgnored() throws {
        let package = try golden()
        let base = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(package)) as? [String: Any])
        for (field, value) in [("executable", "file:///tmp/program" as Any), ("edges", NSNull() as Any)] {
            var object = base
            var manifest = object["manifest"] as! [String: Any]
            var presets = manifest["configurations"] as! [[String: Any]]
            presets[0][field] = value; manifest["configurations"] = presets; object["manifest"] = manifest
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionPackage.self, from: JSONSerialization.data(withJSONObject: object)))
        }
    }
    func testOversizedPortableInputIsRejectedBeforeDecoding() throws {
        let path = try temporary().appendingPathComponent("oversized.json")
        try Data(count: 8 * 1024 * 1024 + 1).write(to: path)
        XCTAssertThrowsError(try ExtensionPackageLoader.load(from: path)) {
            XCTAssertEqual(($0 as? ExtensionDiagnostic)?.code, "package_too_large")
        }
    }

    func testAPIMismatchReportsTheCurrentFormat() throws {
        var package = try golden(); package.manifest.apiVersion = 16
        XCTAssertThrowsError(try JSONDecoder().decode(ExtensionPackage.self, from: JSONEncoder().encode(package))) {
            XCTAssertEqual(($0 as? ExtensionDiagnostic)?.code, "unsupported_api_version")
            XCTAssertEqual(($0 as? ExtensionDiagnostic)?.message, "Format 17 requires API 17.")
        }
    }

    func testPrePublicAndFutureFormatsAreRejected() throws {
        for version in [0, 8, 9, 10, 11, 12, 13, 14, 15, 16, 18] {
            var package = try golden(); package.manifest.formatVersion = version; package.manifest.apiVersion = version
            XCTAssertTrue(codes(package).contains("unsupported_format_version"))
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionPackage.self, from: JSONEncoder().encode(package)))
        }
    }
}

private extension ExtensionGesture {
    var dial: ExtensionDialDefinition {
        get { guard case .dial(let dial) = definition else { preconditionFailure("Expected Dial fixture") }; return dial }
        set { definition = .dial(newValue) }
    }
}
