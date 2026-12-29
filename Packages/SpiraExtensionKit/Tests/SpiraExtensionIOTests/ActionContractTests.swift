import SpiraExtensionIO
import Foundation
import XCTest
@testable import SpiraExtensionKit

final class ActionContractTests: XCTestCase {
    private var checkout: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() }
    private func example() throws -> ExtensionPackage {
        let file = checkout.appendingPathComponent("Extensions/Examples/foundational-actions/manifest.json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        json["formatVersion"] = 17; json["apiVersion"] = 17; json["scope"] = ["kind": "universal"]; json["gestures"] = []
        let manifest = try JSONDecoder().decode(ExtensionManifest.self, from: JSONSerialization.data(withJSONObject: json))
        return .init(manifest: manifest, gestures: [])
    }

    func testModifierOnlyKeysAreNotExecutableShortcuts() {
        for key in UInt16(54)...63 {
            let action = ExtensionActionConfiguration.keyboardShortcut(.init(keyCode: key, modifiers: [.command], display: "⌘"))
            XCTAssertTrue(action.diagnostics().contains { $0.code == "modifier_key_only" })
        }
        XCTAssertTrue(ExtensionActionConfiguration.keyboardShortcut(.init(keyCode: 0, modifiers: [.command], display: "⌘A")).diagnostics().isEmpty)
    }
    func testCurrentActionsRoundTripAndRejectEarlierFormats() throws {
        let source = try example()
        XCTAssertEqual(ExtensionPackageValidator.validate(source), [])
        XCTAssertEqual(try JSONDecoder().decode(ExtensionPackage.self, from: JSONEncoder().encode(source)), source)
        for version in [1, 2] {
            var older = source; older.manifest.formatVersion = version; older.manifest.apiVersion = version
            XCTAssertEqual(ExtensionPackageValidator.validate(older).filter { $0.code == "unsupported_format_version" }.count, 1)
        }
        var mismatch = source; mismatch.manifest.apiVersion = 2
        XCTAssertTrue(ExtensionPackageValidator.validate(mismatch).contains { $0.code == "unsupported_api_version" })
    }
    func testActionSyntaxChecksAndStrictShortcutShape() throws {
        let valid = ExtensionActionConfiguration.keyboardShortcut(.init(keyCode: 40, modifiers: [.command], display: "Cmd K"))
        XCTAssertEqual(valid.diagnostics(), [])
        XCTAssertTrue(ExtensionActionConfiguration.keyboardShortcut(.init(keyCode: 128, modifiers: [.command, .command], display: "")).diagnostics().contains { $0.code == "invalid_key_code" })
        XCTAssertFalse(ExtensionActionConfiguration.launchApplication(bundleIdentifier: "bad id").diagnostics().isEmpty)
        for value in ["javascript:alert(1)", "file:///tmp/a", "https://", "https://example.com/a b", "https://example.com/%GG", "mailto:"] {
            XCTAssertFalse(ExtensionActionConfiguration.openURL(value).diagnostics().isEmpty, value)
        }
        for value in ["https://example.com", "HTTP://example.com", "mailto:test@example.com"] {
            XCTAssertEqual(ExtensionActionConfiguration.openURL(value).diagnostics(), [], value)
        }
        let invalid = Data(#"{"type":"keyboardShortcut","shortcut":{"keyCode":40,"modifiers":["command"],"display":"K","script":"run"}}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(ExtensionActionConfiguration.self, from: invalid))
        for kind in ["shellCommand", "appleScript"] {
            let data = Data("{\"type\":\"\(kind)\",\"command\":\"ignored\"}".utf8)
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionActionConfiguration.self, from: data))
        }
    }

    func testCheckedInConfigurationSchemasMatchRegistry() throws {
        let schema = try JSONSerialization.jsonObject(with: Data(contentsOf: checkout.appendingPathComponent("Schemas/extension-gesture.schema.json"))) as! [String: Any]
        let items = (schema["$defs"] as! [String: Any])["action"] as! [String: Any]
        let fields = items["properties"] as! [String: Any]
        let config = fields["configuration"] as! [String: Any]
        let variants = config["oneOf"] as! [[String: Any]]
        for descriptor in ActionRegistry.packageDescriptors {
            let entry = variants.first { (($0["properties"] as? [String: Any])?["type"] as? [String: String])?["const"] == descriptor.type.rawValue && (($0["properties"] as? [String: Any])?["needsLocalSetup"] == nil) }
            XCTAssertTrue(NSDictionary(dictionary: try XCTUnwrap(entry)).isEqual(to: descriptor.configurationSchema), descriptor.type.rawValue)
        }
        XCTAssertEqual(variants.count, ActionRegistry.packageDescriptors.count + 1)
    }
}
