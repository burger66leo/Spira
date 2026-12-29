import SpiraExtensionIO
import Foundation
import XCTest
@testable import SpiraExtensionKit

final class RaycastTests: XCTestCase {
    private let base = "raycast://extensions/raycast/tools/search"
    private var checkout: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }
    private func failure(_ value: String, code: String, path: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try RaycastDeeplink(value), file: file, line: line) { error in
            XCTAssertEqual((error as? ExtensionDiagnostic)?.code, code, file: file, line: line)
            XCTAssertEqual((error as? ExtensionDiagnostic)?.path, path, file: file, line: line)
        }
    }
    private func sample() throws -> ExtensionPackage {
        let root = checkout.appendingPathComponent("Extensions/Examples/raycast-multitool")
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("manifest.json"))) as? [String: Any])
        object["formatVersion"] = 17; object["apiVersion"] = 17
        let manifest = try JSONDecoder().decode(ExtensionManifest.self, from: JSONSerialization.data(withJSONObject: object))
        let templates = try manifest.gestures.map { try JSONDecoder().decode(ExtensionGesture.self, from: Data(contentsOf: root.appendingPathComponent($0))) }
        return .init(manifest: manifest, gestures: templates)
    }
    func testStrictPathAndEncoding() throws {
        let parsed = try RaycastDeeplink("raycast://extensions/ray%63ast/tools/search")
        XCTAssertEqual(parsed.owner, "raycast"); XCTAssertEqual(parsed.extensionName, "tools"); XCTAssertEqual(parsed.commandName, "search")
        for value in ["https://extensions/a/b/c", "raycast://host/a/b/c", "raycast://extensions/a/b", base + "/", base + "/extra", "raycast://extensions//b/c", "raycast://extensions/a/../c", "raycast://extensions/a/%2E%2E/c", "raycast://extensions/a/b%2Fc/d", "raycast://extensions/a/b%5Cc/d", "raycast://user@extensions/a/b/c", "raycast://extensions:42/a/b/c", base + "#fragment", base + "#", base + " ", base + "\n", "raycast://extensions/a/中文/c"] {
            failure(value, code: "invalid_deeplink", path: "deeplink")
        }
        for suffix in ["%", "%2", "%GG", "?x=%G0", "?%ZZ=value", "?x=%FF", "?%FF=value"] {
            failure(base + suffix, code: "invalid_percent_encoding", path: "deeplink")
        }
    }
    func testKnownQueryValidationAndDiagnostics() {
        failure(base + "?launchType=background&launch%54ype=userInitiated", code: "duplicate_query_option", path: "launchType")
        failure(base + "?fallbackText=&fallbackText=x", code: "duplicate_query_option", path: "fallbackText")
        failure(base + "?arguments", code: "invalid_query_option", path: "arguments")
        for value in ["", "foreground", "BACKGROUND"] { failure(base + "?launchType=" + value, code: "invalid_launch_type", path: "launchType") }
        for key in ["arguments", "context"] {
            for value in ["", "%5B%5D", "null", "true", "42", "%7B", "%22text%22"] {
                failure(base + "?" + key + "=" + value, code: "invalid_\(key)_json", path: key)
            }
        }
    }
    func testOptionRoundTripsAndUnknownPreservation() throws {
        let original = base + "?custom=%2f%2F&flag&custom=two+words&fallbackText="
        let parsed = try RaycastDeeplink(original)
        XCTAssertEqual(parsed.original, original)
        XCTAssertEqual(try parsed.launchOptions.fallbackText, "")
        XCTAssertEqual(try parsed.replacingOptions(parsed.launchOptions), original)
        let options = RaycastLaunchOptions(launchType: "background", argumentsJSON: "{\"query\":\"中文 & + / ? = # %\"}", contextJSON: "{ \"nested\": {\"values\":[1,true,null]} }", fallbackText: "搜尋 & + # 100%")
        let edited = try parsed.replacingOptions(options)
        XCTAssertTrue(edited.hasPrefix(base + "?custom=%2f%2F&flag&custom=two+words&launchType=background&arguments="))
        XCTAssertEqual(try RaycastDeeplink(edited).launchOptions, options)
        XCTAssertEqual(try JSONDecoder().decode(RaycastLaunchOptions.self, from: JSONEncoder().encode(options)), options)
        let cleared = try parsed.replacingOptions(.init())
        XCTAssertEqual(cleared, base + "?custom=%2f%2F&flag&custom=two+words")
        XCTAssertNil(try RaycastDeeplink(cleared).launchOptions.fallbackText)
        XCTAssertEqual(try RaycastDeeplink(base + "?fallbackText=a+b").launchOptions.fallbackText, "a+b")
        XCTAssertEqual(try RaycastDeeplink(base + "?").replacingOptions(.init()), base + "?")
        XCTAssertEqual(try RaycastDeeplink(base + "?&&unknown=").replacingOptions(.init(fallbackText: "")), base + "?&&unknown=&fallbackText=")
        XCTAssertThrowsError(try parsed.replacingOptions(.init(argumentsJSON: "[]")))
        XCTAssertThrowsError(try parsed.replacingOptions(.init(contextJSON: "null")))
        XCTAssertThrowsError(try parsed.replacingOptions(.init(launchType: "invalid")))
    }
    func testValidatorUsesSharedParserPaths() throws {
        var package = try sample()
        package.manifest.operations[0].isEnabled = true
        for (suffix, code, path) in [("/extra", "invalid_deeplink", ""), ("?launchType=oops", "invalid_launch_type", ".launchType"), ("?arguments=%5B%5D", "invalid_arguments_json", ".arguments"), ("?context=%", "invalid_percent_encoding", "")] {
            package.manifest.operations[0].configuration = .raycastCommand(deeplink: base + suffix)
            XCTAssertTrue(ExtensionPackageValidator.validate(package).contains(.init(code: code, path: "manifest.operations.0.configuration.deeplink" + path, message: (try? diagnosticFor(base + suffix)) ?? "")))
        }
    }
    private func diagnosticFor(_ value: String) throws -> String {
        do { _ = try RaycastDeeplink(value); return "" } catch let error as ExtensionDiagnostic { return error.message }
    }
    func testUnboundSlotsInstallAndPortableRoundTrip() throws {
        let package = try sample()
        XCTAssertTrue(ExtensionPackageValidator.validate(package).isEmpty)
        XCTAssertTrue(package.manifest.operations.allSatisfy { !$0.isEnabled && $0.slot?.required == true })
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let portableFile = root.appendingPathComponent("portable.json")
        try JSONEncoder().encode(package).write(to: portableFile)
        XCTAssertEqual(try ExtensionPackageLoader.load(from: portableFile), package)
        XCTAssertEqual(try JSONDecoder().decode(ExtensionPackage.self, from: JSONEncoder().encode(package)), package)
        let wire = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(package.manifest.operations[0])) as? [String: Any])
        let configuration = try XCTUnwrap(wire["configuration"] as? [String: Any])
        XCTAssertEqual(configuration["needsLocalSetup"] as? Bool, true); XCTAssertNil(configuration["deeplink"])
    }
    func testSlotMismatchesAndVersionGating() throws {
        let package = try sample()
        func codes(_ change: (inout ExtensionPackage) -> Void) -> Set<String> {
            var copy = package; change(&copy); return Set(ExtensionPackageValidator.validate(copy).map(\.code))
        }
        XCTAssertTrue(codes { $0.manifest.operations[0].id = "missing-slot" }.contains("invalid_action_reference"))
        XCTAssertTrue(codes { $0.manifest.formatVersion = 6; $0.manifest.apiVersion = 6 }.contains("unsupported_format_version"))
        XCTAssertTrue(codes { $0.manifest.apiVersion = 6 }.contains("unsupported_api_version"))
        XCTAssertTrue(codes { $0.manifest.operations[0].isEnabled = true }.contains("unbound_action_enabled"))
        XCTAssertTrue(codes { $0.manifest.operations[0].slot?.provider = "shell" }.contains("provider_mismatch"))
        XCTAssertTrue(codes { $0.manifest.operations[0].slot?.capability = "continuous" }.contains("capability_mismatch"))
        XCTAssertTrue(codes { $0.manifest.operations[0].configuration = .volume }.contains("provider_mismatch"))
        XCTAssertTrue(codes { $0.gestures[0].edge.interaction = .continuous(.init(actionID: "search")) }.contains("capability_mismatch"))
        XCTAssertTrue(codes { $0.manifest.operations[0].slot?.title = [:] }.contains("missing_english"))
        XCTAssertTrue(codes { $0.manifest.operations[0].slot?.summary["zh-Hant"] = " " }.contains("empty_translation"))
        XCTAssertTrue(codes { $0.manifest.operations[0].configuration = .needsLocalSetup("shell") }.contains("unsupported_action"))
        XCTAssertTrue(codes { $0.manifest.operations[0].slot = nil }.contains("missing_setup_slot"))
        XCTAssertTrue(codes { $0.manifest.operations[0].configuration = .raycastCommand(deeplink: base) }.contains("disabled_action_reference"))
        XCTAssertTrue(codes { $0.manifest.operations[0].configuration = .raycastCommand(deeplink: base); $0.manifest.operations[0].isEnabled = true }.isEmpty)
    }
    func testConfiguredCommandsCanBecomeLocalSlotsInCurrentFormat() throws {
        let old = try sample()
        XCTAssertEqual(old.manifest.formatVersion, 17)
        let encoded = try JSONEncoder().encode(old)
        XCTAssertEqual(try JSONDecoder().decode(ExtensionPackage.self, from: encoded), old)
        XCTAssertTrue(String(decoding: encoded, as: UTF8.self).contains("needsLocalSetup"))
        var upgraded = old
        XCTAssertTrue(ExtensionPackageValidator.validate(upgraded).isEmpty)
        upgraded.manifest.operations[0].configuration = .raycastCommand(deeplink: base)
        XCTAssertTrue(ExtensionPackageValidator.validate(upgraded).contains { $0.code == "disabled_action_reference" })
    }
    func testRepositoryRevisionPreservesIdentityWhenChangingToLocalSlots() throws {
        let old = try sample()
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let portableFile = root.appendingPathComponent("portable.json")
        try JSONEncoder().encode(old).write(to: portableFile)
        XCTAssertEqual(try ExtensionPackageLoader.load(from: portableFile), old)
        var next = old
        next.manifest.version = "2.0.0"
        for j in next.manifest.operations.indices where next.manifest.operations[j].configuration.type == "windowCommand" {
            next.manifest.operations[j].configuration = .needsLocalSetup("raycastCommand")
            next.manifest.operations[j].isEnabled = false
            next.manifest.operations[j].slot = .init(required: true, title: ["en": "Command"], summary: ["en": "Choose a command"])
        }
        XCTAssertTrue(ExtensionPackageValidator.validate(next).isEmpty)
        try JSONEncoder().encode(next).write(to: portableFile)
        XCTAssertEqual(try ExtensionPackageLoader.load(from: portableFile), next)
        XCTAssertEqual(next.manifest.id, old.manifest.id)
        XCTAssertEqual(next.gestures.map(\.id), old.gestures.map(\.id))
    }
    func testSetupWireRejectsAmbiguityAndRuntimeFields() {
        for wire in [#"{"type":"raycastCommand","needsLocalSetup":true,"deeplink":"raycast://extensions/a/b/c"}"#, #"{"type":"raycastCommand","needsLocalSetup":false}"#, #"{"type":"raycastCommand","needsLocalSetup":null}"#, #"{"type":"shell","needsLocalSetup":true}"#, #"{"type":"raycastCommand","needsLocalSetup":true,"script":"echo test"}"#] {
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionActionConfiguration.self, from: Data(wire.utf8)), wire)
        }
    }
    func testCheckedInRaycastSamplesAndSchemaContract() throws {
        for folder in ["raycast-command", "raycast-multitool"] {
            XCTAssertTrue(ExtensionPackageValidator.validate(try ExtensionPackageLoader.load(from: checkout.appendingPathComponent("Extensions/Examples/" + folder))).isEmpty)
        }
        let schema = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: checkout.appendingPathComponent("Schemas/extension-gesture.schema.json"))) as? [String: Any])
        let item = (schema["$defs"] as! [String: Any])["action"] as! [String: Any]
        let actionFields = item["properties"] as! [String: Any]
        let slot = actionFields["slot"] as! [String: Any]
        let slotFields = slot["properties"] as! [String: Any]
        XCTAssertEqual((slotFields["capability"] as! [String: String])["const"], ExtensionActionSlot(required: true, title: [:], summary: [:]).capability)
        XCTAssertEqual((slotFields["provider"] as! [String: String])["const"], ExtensionActionSlot(required: true, title: [:], summary: [:]).provider)
        let configs = (actionFields["configuration"] as! [String: Any])["oneOf"] as! [[String: Any]]
        let setup = configs.first { ($0["properties"] as? [String: Any])?["needsLocalSetup"] != nil }!
        XCTAssertEqual(Set(setup["required"] as! [String]), ["type", "needsLocalSetup"])
        let configured = configs.first { ($0["properties"] as? [String: Any])?["deeplink"] != nil }!
        let link = (configured["properties"] as! [String: Any])["deeplink"] as! [String: Any]
        let regex = try NSRegularExpression(pattern: link["pattern"] as! String)
        for value in [base, base + "?arguments=%7B%7D", "raycast://host/a/b/c", base + "/extra", base + "#fragment", base + "?x=%GG"] {
            let schemaAccepts = regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil
            XCTAssertEqual(schemaAccepts, (try? RaycastDeeplink(value)) != nil, value)
        }
    }
}

private extension ExtensionGesture {
    var edge: ExtensionEdgeDefinition {
        get { guard case .edge(let edge) = definition else { preconditionFailure("Expected Edge fixture") }; return edge }
        set { definition = .edge(newValue) }
    }
}
