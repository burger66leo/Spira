import SpiraExtensionIO
import Foundation
import XCTest
@testable import SpiraExtensionKit

final class ExtensionKitTests: XCTestCase {
    func sample() -> ExtensionPackage {
        let operations: [ExtensionAction] = [
                .init(id: "left", name: "Left", icon: "rectangle", configuration: .windowCommand(.leftHalf)),
                .init(id: "right", name: "Right", icon: "rectangle", configuration: .windowCommand(.rightHalf))]
        return .init(manifest: .init(id: "org.example.desk", title: ["en": "Desk"], guide: ["en": "Use the window layout gesture."], version: "1.0.0", author: "Example", license: "MIT", scope: .universal, gestures: ["templates/window.json"], operations: operations), gestures: [
            .init(id: "split", title: ["en": "Split"], summary: ["en": "Choose a layout"], definition: .edge(.init(category: "windows", axis: "horizontal", interaction: .staged([.init(negativeActionID: "left", positiveActionID: "right")]))))])
    }
    func temporary() throws -> URL {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }
    func codes(_ p: ExtensionPackage) -> Set<String> { Set(ExtensionPackageValidator.validate(p).map(\.code)) }
    func assertCode(_ code: String, _ block: () throws -> Void, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try block(), file: file, line: line) { error in
            XCTAssertEqual((error as? ExtensionDiagnostic)?.code, code, file: file, line: line)
        }
    }
    func testRoundTripFolderAndPortableFile() throws {
        let package = sample(), root = try temporary()
        XCTAssertEqual(codes(package), [])
        let folder = root.appendingPathComponent("authored")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(package.manifest).write(to: folder.appendingPathComponent("manifest.json"))
        for (path, template) in zip(package.manifest.gestures, package.gestures) {
            let file = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(template).write(to: file)
        }
        XCTAssertEqual(try ExtensionPackageLoader.load(from: folder), package)
        let file = root.appendingPathComponent("portable.json")
        try JSONEncoder().encode(package).write(to: file)
        XCTAssertEqual(try ExtensionPackageLoader.load(from: file), package)
    }
    func testAllSemanticErrorsAreCollected() {
        var package = sample(); package.manifest.formatVersion = 16; package.manifest.apiVersion = 2
        package.gestures[0].edge.category = "arbitrary"; package.gestures[0].edge.axis = "diagonal"
        package.gestures[0].title = [:]; package.gestures[0].summary = [:]
        package.gestures[0].edge.interaction = .staged([.init(negativeActionID: "missing", positiveActionID: "left")])
        package.manifest.operations[0].configuration = .volume
        let errors = codes(package)
        for code in ["unsupported_format_version", "unsupported_api_version", "invalid_category", "invalid_axis", "missing_english", "invalid_action_reference", "capability_mismatch"] { XCTAssertTrue(errors.contains(code), code) }
    }
    func testDuplicateAndConflictingIDs() {
        var package = sample(); package.manifest.operations.append(package.manifest.operations[0]); package.gestures.append(package.gestures[0]); package.manifest.gestures.append("templates/another.json")
        XCTAssertTrue(codes(package).contains("duplicate_gesture_id")); XCTAssertTrue(codes(package).contains("duplicate_operation_id"))
        package.manifest.operations[0].name = "Changed"
        XCTAssertTrue(codes(package).contains("duplicate_operation_id"))
    }
    func testCapabilitiesAndActionPayloads() {
        var package = sample()
        package.gestures[0].edge.interaction = .continuous(.init(actionID: "left"))
        XCTAssertTrue(codes(package).contains("capability_mismatch"))
        XCTAssertThrowsError(try JSONDecoder().decode(ExtensionActionConfiguration.self, from: Data(#"{"type":"rectangleCommand","command":"fullscreenSpace"}"#.utf8)))
        for invalid in ["https://example.com", "raycast://", "raycast://user:password@host/command", "raycast://host/with space"] {
            package.manifest.operations[0].configuration = .raycastCommand(deeplink: invalid)
            XCTAssertTrue(codes(package).contains("invalid_deeplink"), invalid)
        }
        package.manifest.operations[0].configuration = .macOSShortcut(shortcutName: " ")
        XCTAssertTrue(codes(package).contains("empty_field"))
        package.manifest.operations[0].isEnabled = false
        XCTAssertTrue(codes(package).contains("disabled_action_reference"))
    }
    func testRejectIncompatibleAndUnknownWireFields() throws {
        let root = try temporary(); let file = root.appendingPathComponent("package.json")
        let base = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(sample())) as? [String: Any])
        for injection in ["control", "unexpected"] {
            var object = base; var templates = object["gestures"] as! [[String: Any]]; var definition = templates[0]["definition"] as! [String: Any]; var interaction = definition["interaction"] as! [String: Any]
            interaction[injection] = ["actionID": "left", "fullRangeDistance": 0.5]; definition["interaction"] = interaction; templates[0]["definition"] = definition; object["gestures"] = templates
            try JSONSerialization.data(withJSONObject: object).write(to: file)
            assertCode("unknown_field") { _ = try ExtensionPackageLoader.load(from: file) }
        }
        var object = base; var manifest = object["manifest"] as! [String: Any]; var actions = manifest["operations"] as! [[String: Any]]
        actions[0]["configuration"] = ["type": "volume", "layout": "leftHalf"]; manifest["operations"] = actions; object["manifest"] = manifest
        try JSONSerialization.data(withJSONObject: object).write(to: file)
        assertCode("unknown_field") { _ = try ExtensionPackageLoader.load(from: file) }
        actions[0]["configuration"] = ["type": "shellCommand", "command": "echo test"]; manifest["operations"] = actions; object["manifest"] = manifest
        try JSONSerialization.data(withJSONObject: object).write(to: file)
        assertCode("unsupported_action") { _ = try ExtensionPackageLoader.load(from: file) }
    }
    func testMalformedAndMissingJSONFields() throws {
        let file = try temporary().appendingPathComponent("package.json")
        for text in ["{", "{}", "{\"manifest\":null,\"templates\":[]}"] {
            try Data(text.utf8).write(to: file)
            assertCode("malformed_json") { _ = try ExtensionPackageLoader.load(from: file) }
        }
    }
    func testPathTraversalAndSymlinkInput() throws {
        let root = try temporary(); let folder = root.appendingPathComponent("input"); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var package = sample()
        for path in ["../escape.json", "/absolute.json", "nested/../../escape.json", "nested\\escape.json", "manifest.json", "nested//escape.json", "./escape.json"] {
            package.manifest.gestures = [path]
            try JSONEncoder().encode(package.manifest).write(to: folder.appendingPathComponent("manifest.json"))
            assertCode("unsafe_path") { _ = try ExtensionPackageLoader.load(from: folder) }
            XCTAssertTrue(codes(package).contains("unsafe_path"))
        }
        let outside = root.appendingPathComponent("outside.json"); try JSONEncoder().encode(sample()).write(to: outside)
        let linked = root.appendingPathComponent("linked.json"); try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: outside)
        assertCode("symlink_not_allowed") { _ = try ExtensionPackageLoader.load(from: linked) }
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("unreferenced.json"), withDestinationURL: outside)
        assertCode("symlink_not_allowed") { _ = try ExtensionPackageLoader.load(from: folder) }
        let linkedParent = root.appendingPathComponent("linked-parent"); try FileManager.default.createSymbolicLink(at: linkedParent, withDestinationURL: root)
        assertCode("symlink_not_allowed") { _ = try ExtensionPackageLoader.load(from: linkedParent.appendingPathComponent("outside.json")) }
    }
    func testUnsafePackageIdentifiersAreRejected() {
        for id in ["../../victim", "org.example.bad\n", "spira.builtins"] {
            var bad = sample(); bad.manifest.id = id
            XCTAssertTrue(codes(bad).contains("invalid_package_id"))
        }
    }
    func testPortableNullAxisIsRejected() throws {
        let file = try temporary().appendingPathComponent("package.json")
        var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(sample())) as! [String: Any]
        var templates = object["gestures"] as! [[String: Any]]
        var definition = templates[0]["definition"] as! [String: Any]
        definition["axis"] = NSNull(); templates[0]["definition"] = definition; object["gestures"] = templates
        try JSONSerialization.data(withJSONObject: object).write(to: file)
        assertCode("malformed_json") { _ = try ExtensionPackageLoader.load(from: file) }
    }
    func testNativeInteractionBoundaries() {
        var package = sample()
        for count in 1...5 {
            package.gestures[0].edge.interaction = .staged((0..<count).map { _ in .init(negativeActionID: "left", positiveActionID: "right") })
            XCTAssertEqual(codes(package), [])
        }
        for count in [0, 6] {
            package.gestures[0].edge.interaction = .staged((0..<count).map { _ in .init(negativeActionID: "left", positiveActionID: "right") })
            XCTAssertTrue(codes(package).contains("invalid_stages"))
        }
        package.manifest.operations[0].configuration = .volume
        package.gestures[0].edge.interaction = .continuous(.init(actionID: "left"))
        XCTAssertEqual(codes(package), [])
    }
    func testSemVerPrecedence() {
        let ordered = ["1.0.0-alpha", "1.0.0-alpha.1", "1.0.0-alpha.beta", "1.0.0-beta", "1.0.0-beta.2", "1.0.0-beta.11", "1.0.0-rc.1", "1.0.0", "2.0.0"]
        for pair in zip(ordered, ordered.dropFirst()) { XCTAssertLessThan(SemanticVersion(pair.0)!, SemanticVersion(pair.1)!) }
        for invalid in ["01.0.0", "1.0", "1.0.0-alpha.01", "1.0.0+"] { XCTAssertNil(SemanticVersion(invalid)) }
        XCTAssertEqual(SemanticVersion("1.0.0+a"), SemanticVersion("1.0.0+b"))
    }
    func testCheckedInSamples() throws {
        let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let folder = checkout.appendingPathComponent("Extensions/Examples/desk-controls")
        XCTAssertThrowsError(try ExtensionPackageLoader.load(from: folder))
    }

    func testBundledJSONSourcesUseOrdinaryPackageValidation() throws {
        let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for (name, count) in [("windows", 7)] {
            let package = try ExtensionPackageLoader.load(from: checkout.appendingPathComponent("Spira/Resources/Extensions/" + name))
            XCTAssertEqual(ExtensionPackageValidator.validate(package), [])
            XCTAssertEqual(package.gestures.count, count)
            XCTAssertEqual(package.manifest.id, "app.spira." + name)
            let languages = Set(["zh-Hant", "zh-Hans", "ja", "en", "fr", "it", "de", "es"])
            XCTAssertTrue(package.gestures.allSatisfy { Set($0.title.keys) == languages && Set($0.summary.keys) == languages })
        }
    }
}

private extension ExtensionGesture {
    var edge: ExtensionEdgeDefinition {
        get { guard case .edge(let edge) = definition else { preconditionFailure("Expected Edge fixture") }; return edge }
        set { definition = .edge(newValue) }
    }
}
