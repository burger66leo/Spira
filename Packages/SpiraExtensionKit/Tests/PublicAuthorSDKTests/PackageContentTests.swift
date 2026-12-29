import Foundation
import XCTest
import SpiraExtensionKit
import SpiraExtensionIO

final class PackageContentTests: XCTestCase {
    func testGuideRequiresContentAndSupportsOneLanguageWithoutEnglish() throws {
        var package = package()
        package.manifest.guide = ["zh-Hant": "## 開始"]
        XCTAssertTrue(ExtensionPackageValidator.validate(package).isEmpty)
        XCTAssertEqual(package.manifest.localizedGuide(locale: "fr"), "## 開始")

        let data = try JSONEncoder().encode(package)
        XCTAssertEqual(try JSONDecoder().decode(ExtensionPackage.self, from: data), package)
        package.manifest.guide = [:]
        XCTAssertTrue(ExtensionPackageValidator.validate(package).contains { $0.code == "missing_guide" })

        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var manifest = try XCTUnwrap(root["manifest"] as? [String: Any])
        manifest.removeValue(forKey: "guide")
        root["manifest"] = manifest
        let missingGuide = try JSONSerialization.data(withJSONObject: root)
        XCTAssertThrowsError(try JSONDecoder().decode(ExtensionPackage.self, from: missingGuide))
    }

    func testFrozenFormat16RejectsWithoutChangingBytes() throws {
        for name in ["format-16-prepublic.json", "format-16-package-unit-prepublic.json"] {
            let url = try XCTUnwrap(Bundle.module.resourceURL).appendingPathComponent("Fixtures/" + name)
            let bytes = try Data(contentsOf: url)
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionPackage.self, from: bytes))
            XCTAssertThrowsError(try ExtensionPackageLoader.load(from: url))
            XCTAssertEqual(try Data(contentsOf: url), bytes)
        }
    }

    func testFrozenFormat15RejectsBeforeReadingOldAppearanceAndKeepsOriginalBytes() throws {
        let file = try XCTUnwrap(Bundle.module.resourceURL).appendingPathComponent("Fixtures/format-15-prepublic.json")
        let original = try Data(contentsOf: file)
        XCTAssertThrowsError(try ExtensionPackageLoader.load(from: file))
        XCTAssertThrowsError(try JSONDecoder().decode(ExtensionPackage.self, from: original))
        XCTAssertEqual(try Data(contentsOf: file), original)
    }

    func testFrozenFormat14BaselineRejectsWithoutChangingBytes() throws {
        let file = try XCTUnwrap(Bundle.module.resourceURL).appendingPathComponent("Fixtures/format-14-prepublic.json")
        let bytes = try Data(contentsOf: file)
        XCTAssertEqual(ActionRegistry.currentPackageVersion, 17)
        XCTAssertThrowsError(try ExtensionPackageLoader.load(from: file))
        XCTAssertThrowsError(try JSONDecoder().decode(ExtensionPackage.self, from: bytes))
        XCTAssertEqual(try Data(contentsOf: file), bytes)
    }

    func testPreviousPackageFormatTwelveRejectsWithoutChangingBytes() throws {
        let file = try XCTUnwrap(Bundle.module.resourceURL).appendingPathComponent("Fixtures/format-12-prepublic.json")
        let bytes = try Data(contentsOf: file)
        XCTAssertThrowsError(try ExtensionPackageLoader.load(from: file))
        XCTAssertEqual(try Data(contentsOf: file), bytes)
    }

    func testLocalizedOperationTitlesRoundTripAndValidate() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        var package = try ExtensionPackageLoader.load(from: root.appendingPathComponent("Examples/FinderDial"))
        XCTAssertEqual(ExtensionPackageValidator.validate(package), [])
        let action = try XCTUnwrap(package.manifest.operations.first)
        for locale in ["en", "zh-Hant", "zh-Hans", "ja", "fr", "it", "de", "es"] {
            XCTAssertEqual(action.localizedName(locale: locale), action.title?[locale])
        }
        XCTAssertEqual(action.localizedName(locale: "zh-TW"), "返回")
        XCTAssertEqual(action.localizedName(locale: "fr-CA"), "Retour")
        XCTAssertEqual(action.localizedName(locale: "ko"), "Back")
        XCTAssertEqual(try JSONDecoder().decode(ExtensionPackage.self, from: JSONEncoder().encode(package)), package)
        package.manifest.operations[0].title = ["en": "Back", " ": "Invalid locale"]
        XCTAssertTrue(ExtensionPackageValidator.validate(package).contains { $0.code == "empty_translation" })
        package.manifest.operations[0].title = ["ja": "戻る"]
        XCTAssertTrue(ExtensionPackageValidator.validate(package).contains { $0.code == "missing_english" })
        package.manifest.operations[0].title = ["en": "Back", "fr": " "]
        XCTAssertTrue(ExtensionPackageValidator.validate(package).contains { $0.code == "empty_translation" })
    }

    func testFrozenPrepublicFormatElevenIsRejectedWithoutChangingSource() throws {
        let file = try XCTUnwrap(Bundle.module.resourceURL).appendingPathComponent("Fixtures/format-11-prepublic.json")
        let original = try Data(contentsOf: file)
        XCTAssertThrowsError(try ExtensionPackageLoader.load(from: file))
        XCTAssertEqual(try Data(contentsOf: file), original)
    }

    private func operation(_ id: String, scalar: Bool = false) -> ExtensionAction {
        .init(id: id, name: id, icon: "circle", configuration: scalar ? .volume : .windowCommand(.leftHalf))
    }
    private func package() -> ExtensionPackage {
        let operations = [operation("volume", scalar: true)] + (1...6).map { operation("command\($0)") }
        let edge = ExtensionGesture(id: "volume", title: ["en": "Volume"], summary: ["en": "Adjust volume"],
            definition: .edge(.init(category: "volume", interaction: .staged([.init(negativeActionID: "command1", positiveActionID: "command2")]))))
        let dial = ExtensionGesture(id: "commands", title: ["en": "Commands"], summary: ["en": "A Dial"],
            definition: .dial(.init(operationIDs: (1...5).map { "command\($0)" })))
        return .init(manifest: .init(id: "com.example.unit", title: ["en": "Unit"], guide: ["en": "Use the Edge or Dial template."], version: "1.0.0", author: "Example", license: "MIT", scope: .universal,
            gestures: ["volume.json", "commands.json"], operations: operations, configurations: [
                .init(id: "edge", title: ["en": "Volume"], summary: ["en": "An edge only"], edges: [.init(region: "bottom", gestureID: "volume")]),
                .init(id: "dial", title: ["en": "Commands"], summary: ["en": "A Dial only"], dialGestureID: "commands")]), gestures: [edge, dial])
    }
    func testCanonicalIdentityIgnoresOnlyGestureLocators() throws {
        let original = package()
        var moved = original; moved.manifest.gestures = ["moved/edge.json", "moved/dial.json"]
        XCTAssertEqual(try original.canonicalContentData(), try moved.canonicalContentData())
        moved.manifest.scope = .applications(bundleIdentifiers: ["org.mozilla.firefox", "com.apple.Safari"])
        XCTAssertNotEqual(try original.canonicalContentData(), try moved.canonicalContentData())
        let scoped = try moved.canonicalContentData()
        moved.manifest.scope = .applications(bundleIdentifiers: ["com.apple.Safari", "org.mozilla.firefox"])
        XCTAssertEqual(scoped, try moved.canonicalContentData())
        moved.gestures[1].icon = "star.fill"
        XCTAssertNotEqual(scoped, try moved.canonicalContentData())
    }
    func testDialIsIndependentAndLegacyFieldsAreRejected() throws {
        var source = package(); source.manifest.configurations = []
        XCTAssertEqual(try source.content().gestures.count, 2)
        for field in ["version", "category", "axis", "interaction", "triggerDefaults", "icon"] {
            var wire = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(source.gestures[0])) as? [String: Any])
            wire[field] = 1
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionGesture.self, from: JSONSerialization.data(withJSONObject: wire)), field)
        }
        var wrong = source; wrong.gestures[1].definition = .dial(.init(operationIDs: []))
        XCTAssertTrue(codes(wrong).contains("invalid_dial"))
        wrong = source; wrong.manifest.configurations = [.init(id: "wrong", title: ["en": "Wrong"], summary: ["en": "Wrong"], edges: [.init(region: "top", gestureID: "commands")])]
        XCTAssertTrue(codes(wrong).contains("gesture_kind_mismatch"))
    }

    private func codes(_ value: ExtensionPackage) -> Set<String> { Set(ExtensionPackageValidator.validate(value).map(\.code)) }
    func testSimpleFeatureWithoutKitsLoadsPacksAndPreservesTemplateOperations() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let package = try ExtensionPackageLoader.load(from: root.appendingPathComponent("Examples/WindowHalves"))
        let content = try package.content()
        XCTAssertTrue(content.configurations.isEmpty)
        XCTAssertEqual(content.operations.map(\.id), ["left", "right"])
        XCTAssertEqual(content.gestures.first?.actions.map(\.id), ["left", "right"])
        let data = try JSONEncoder().encode(package)
        let wire = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let manifest = try XCTUnwrap(wire["manifest"] as? [String: Any])
        XCTAssertNil(manifest["configurations"])
        XCTAssertEqual(try JSONDecoder().decode(ExtensionPackage.self, from: data), package)
        var explicitEmpty = manifest; explicitEmpty["configurations"] = []
        var compatible = wire; compatible["manifest"] = explicitEmpty
        XCTAssertEqual(try JSONDecoder().decode(ExtensionPackage.self, from: JSONSerialization.data(withJSONObject: compatible)), package)
    }
    func testResolvedTemplatesKeepAuthoredReferencesAndOperationOrder() throws {
        var source = package()

        source.gestures[0].edge.interaction = .staged([
            .init(negativeActionID: "command2", positiveActionID: "command1")
        ])
        let original = source
        let content = try source.content()
        let resolved = try XCTUnwrap(content.gestures.first)
        XCTAssertEqual(resolved.definition, original.gestures[0])
        XCTAssertEqual(resolved.actions.map(\.id), ["command2", "command1"])
        XCTAssertEqual(resolved.actions, [original.manifest.operations[2], original.manifest.operations[1]])
        XCTAssertEqual(source, original)

        // Editing a new author value cannot mutate an already resolved snapshot.
        source.manifest.operations[2].name = "Changed"
        source.gestures[0].edge.interaction = .staged([.init(negativeActionID: "command1", positiveActionID: "command2")])
        XCTAssertEqual(resolved.definition.operationIDs, ["command2", "command1"])
        XCTAssertEqual(resolved.actions.first?.name, "command2")
        let wire = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(resolved.definition)) as? [String: Any])
        XCTAssertNil(wire["operationIDs"])
        XCTAssertNil(wire["actions"])
    }

    func testRetiredCalDaysFixtureIsRejected() throws {
        let file = Bundle.module.resourceURL!.appendingPathComponent("Fixtures/CalDays/caldays.json")
        XCTAssertThrowsError(try ExtensionPackageLoader.load(from: file))
    }

    func testAuthoredResourcesExampleUsesPortableIconsAndIndependentOperations() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let package = try ExtensionPackageLoader.load(from: root.appendingPathComponent("Examples/CustomIcons"))
        XCTAssertEqual(ExtensionPackageValidator.validate(package), [])
        let content = try package.content()
        XCTAssertEqual(content.operations.count, 4)
        XCTAssertEqual(content.gestures.count, 1)
        let documentation = try XCTUnwrap(content.operations.first(where: { $0.id == "documentation" }))
        if case .svg = documentation.icon {} else { XCTFail("Expected authored SVG") }
        XCTAssertEqual(content.operations.first(where: { $0.id == "copy" })?.icon, .systemSymbol("doc.on.doc"))
        XCTAssertEqual(try JSONDecoder().decode(ExtensionPackage.self, from: JSONEncoder().encode(package)), package)
    }

    func testReferencedTemplatesAndIndependentKitPartsRoundTrip() throws {
        let value = package()
        XCTAssertEqual(value.manifest.formatVersion, 17)
        XCTAssertEqual(codes(value), [])
        let decoded = try JSONDecoder().decode(ExtensionPackage.self, from: JSONEncoder().encode(value))
        XCTAssertEqual(decoded, value)
        let content = try decoded.content()
        XCTAssertEqual(content.operations.count, 7) // Package operations are not capped by one Dial's size.
        XCTAssertEqual(content.gestures.first?.actions.map(\.id), ["command1", "command2"])
        XCTAssertEqual(value.manifest.scope, .universal)
        XCTAssertNil(content.configurations[0].dialGestureID)
        XCTAssertTrue(content.configurations[1].edges.isEmpty)
        var tooLarge = value; tooLarge.gestures[1].definition = .dial(.init(operationIDs: (1...6).map { "command\($0)" }))
        XCTAssertTrue(codes(tooLarge).contains("invalid_dial"))
    }
    func testOperationOnlyRepositoryAndPortableDelivery() throws {
        var value = package(); value.gestures = []; value.manifest.gestures = []; value.manifest.configurations = []
        XCTAssertEqual(codes(value), [])
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let portableFile = root.appendingPathComponent("portable.json")
        try JSONEncoder().encode(value).write(to: portableFile)
        XCTAssertEqual(try ExtensionPackageLoader.load(from: portableFile), value)
        let file = root.appendingPathComponent("unit.json")
        try JSONEncoder().encode(value).write(to: file)
        XCTAssertEqual(try ExtensionPackageLoader.load(from: file).content().operations.count, 7)
        var empty = value; empty.manifest.operations = []
        XCTAssertTrue(codes(empty).contains("empty_content"))
    }
    func testInvalidReferencesCapabilitiesAndUnreferencedOperationsAreRejected() throws {
        var value = package(); value.gestures[0].edge.interaction = .staged([.init(negativeActionID: "missing", positiveActionID: "command1")])
        XCTAssertTrue(codes(value).contains("invalid_action_reference"))
        XCTAssertThrowsError(try value.content())
        value = package(); value.manifest.operations.append(value.manifest.operations[0])
        XCTAssertTrue(codes(value).contains("duplicate_operation_id"))
        value = package(); value.gestures[1].definition = .dial(.init(operationIDs: ["volume"]))
        XCTAssertTrue(codes(value).contains("capability_mismatch"))
        value = package(); value.manifest.operations[6].name = ""
        XCTAssertTrue(codes(value).contains("empty_field"))
        value = package(); value.manifest.configurations[0].edges[0].gestureID = "missing"
        XCTAssertTrue(codes(value).contains("missing_configuration_gesture"))
        value = package(); value.gestures[0].edge.interaction = .staged([.init(negativeActionID: "command1", positiveActionID: "command1")])
        XCTAssertEqual(value.gestures[0].operationIDs, ["command1"])
        XCTAssertTrue(ExtensionPackageValidator.validate(value).isEmpty)
    }
    func testWireShapesStayVersionedAndUnknownFieldsAreRejected() throws {
        let value = package()
        var wire = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
        var manifest = try XCTUnwrap(wire["manifest"] as? [String: Any])
        manifest["formatVersion"] = 9; manifest["apiVersion"] = 9; wire["manifest"] = manifest
        XCTAssertThrowsError(try JSONDecoder().decode(ExtensionPackage.self, from: JSONSerialization.data(withJSONObject: wire)))
        var recipeWire = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(value.gestures[0])) as? [String: Any])
        recipeWire["operationIDs"] = ["command1"]
        XCTAssertThrowsError(try JSONDecoder().decode(ExtensionGesture.self, from: JSONSerialization.data(withJSONObject: recipeWire)))
        recipeWire["operationIDs"] = ["volume"]
        recipeWire["actions"] = []
        XCTAssertThrowsError(try JSONDecoder().decode(ExtensionGesture.self, from: JSONSerialization.data(withJSONObject: recipeWire)))
    }
}

private extension ExtensionGesture {
    var edge: ExtensionEdgeDefinition {
        get { guard case .edge(let edge) = definition else { preconditionFailure("Expected Edge fixture") }; return edge }
        set { definition = .edge(newValue) }
    }
}
