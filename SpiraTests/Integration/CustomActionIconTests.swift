import SpiraExtensionIO
import XCTest
import AppKit
import SpiraExtensionKit

@MainActor final class CustomActionIconTests: XCTestCase {
    private var root: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() }
    private func package() throws -> ExtensionPackage { try ExtensionPackageLoader.load(from: root.appendingPathComponent("Packages/SpiraExtensionKit/Examples/CustomIcons")) }
    private func store() throws -> ConfigurationStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return ConfigurationStore(fileURL: directory.appendingPathComponent("config.json"))
    }
    func testSVGRemainsAfterPackageRemovalSaveAndBackupRestore() async throws {
        let package = try package()
        let repositoryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: repositoryURL) }
        let definitions = try GestureSourceAdapter.definitions(from: package, locale: "en")
        let source = try store()
        let supplied = try self.package()
        try source.commit(PackageSourceLifecycle.storing(supplied, in: source.snapshot()), previous: source.snapshot())
        let model = SettingsFeatureModel(dependencies: .init(load: { source.snapshot() }, configurationAccess: .memory(load: { source.snapshot() }, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous
                try source.commit(next, previous: previous)
            }),
            chooseApplication: { nil }, contentCatalog: { config, locale, _ in try .fixture(configuration: config, locale: locale, gestures: definitions) }))
        await model.requestNavigation(.gesture("top"))
        await model.applyGesture(definitions[0].reference, to: model.selectedGesture!, profileID: model.selectedProfileID)

        let expected = definitions[0].actions[0].icon
        let detached = PackageSourceLifecycle.removing(package.manifest.id, from: source.snapshot())
        try source.commit(detached, previous: source.snapshot())
        model.refresh()
        let actionID = try XCTUnwrap(model.selectedGesture?.negativeActionIDs.first)
        let reopened = ConfigurationStore(fileURL: source.fileURL)
        XCTAssertNil(reopened.loadError)
        XCTAssertEqual(reopened.snapshot().action(actionID)?.icon, expected)
        let backup = try ConfigurationSnapshot.encodeForStorage(reopened.snapshot())
        let restored = try ConfigurationRecovery.candidate(backup)
        XCTAssertEqual(restored.action(actionID)?.icon, expected)
    }
    func testReapplyingUpdatedIconDoesNotChangeEarlierAppliedSnapshot() async throws {
        var sourcePackage = try package()
        var catalog = try GestureSourceAdapter.definitions(from: sourcePackage, locale: "en")
        let source = try store()
        let supplied = try self.package()
        try source.commit(PackageSourceLifecycle.storing(supplied, in: source.snapshot()), previous: source.snapshot())
        let model = SettingsFeatureModel(dependencies: .init(load: { source.snapshot() }, configurationAccess: .memory(load: { source.snapshot() }, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous
                try source.commit(next, previous: previous)
            }),
            chooseApplication: { nil }, contentCatalog: { config, locale, _ in try .fixture(configuration: config, locale: locale, gestures: catalog) }))
        await model.requestNavigation(.gesture("top"))
        await model.applyGesture(catalog[0].reference, to: model.selectedGesture!, profileID: model.selectedProfileID)
        let oldBinding = model.selectedGesture!
        let oldID = oldBinding.negativeActionIDs[0]
        let oldIcon = source.snapshot().actions.first { $0.id == oldID }!.icon
        guard case .svg(let oldSVG) = sourcePackage.manifest.operations[0].icon else { return XCTFail("Expected SVG") }
        let updated = try ExtensionSVGIcon(source: oldSVG.source.replacingOccurrences(of: "24 24", with: "32 32"))
        sourcePackage.manifest.operations[0].icon = .svg(updated)
        sourcePackage.manifest.version = "2.0.0"
        catalog = try GestureSourceAdapter.definitions(from: sourcePackage, locale: "en")
        try source.commit(PackageSourceLifecycle.storing(sourcePackage, in: source.snapshot()), previous: source.snapshot())
        model.refresh()
        await model.requestNavigation(.gesture("bottom"))
        await model.applyGesture(catalog[0].reference, to: model.selectedGesture!, profileID: model.selectedProfileID)
        let newID = model.selectedGesture!.negativeActionIDs[0]
        XCTAssertNotEqual(newID, oldID)
        XCTAssertEqual(source.snapshot().actions.first { $0.id == oldID }?.icon, oldIcon)
        XCTAssertEqual(source.snapshot().actions.first { $0.id == newID }?.icon, .svg(updated))
        XCTAssertEqual(source.snapshot().defaultProfile.gestureBindings.first { $0.id == "top" }?.interaction, oldBinding.interaction)
    }

    func testCapturedAppearanceInheritanceAndOldLayerShapeRejection() throws {
        var package = try self.package().manifest
        package.icon = "star.fill"
        package.palette = try .init(foreground: .init("#FFFFFF"), background: .init("#503080"))
        let gesture = ContentAppearanceState.captured(item: nil, package: package, operation: false)
        XCTAssertEqual(gesture.icon, package.icon)
        XCTAssertEqual(gesture.palette, package.palette)
        let operation = ContentAppearanceState.captured(item: nil, package: package, operation: true)
        XCTAssertNil(operation.icon)
        XCTAssertEqual(operation.palette, package.palette)
        XCTAssertEqual(try JSONDecoder().decode(ContentAppearanceState.self, from: JSONEncoder().encode(gesture)), gesture)
        XCTAssertThrowsError(try JSONDecoder().decode(ContentAppearanceState.self,
            from: Data(#"{"baseline":{"icon":"star.fill"},"overrides":{}}"#.utf8)))
    }

    func testEditingOperationPreservesCapturedAppearanceAndSourceRemovalDoesNotChangeIt() throws {
        var before = SpiraConfiguration.demo
        let id = try XCTUnwrap(before.actions.first?.id)
        for p in before.profiles.indices {
            before.profiles[p] = before.profiles[p].mappingOwnedActions { action in
                var action = action
                if action.id == id { action.appearance = .init(icon: "star.fill", palette: try! .init(foreground: .init("#FFFFFF"), background: .init("#503080"))) }
                return action
            }
        }
        let original = try XCTUnwrap(before.action(id))
        var draft = original
        draft.name = "Renamed"
        draft.appearance = .init(icon: "heart.fill")
        let edited = try GestureConfigurationCommand.editAction(draft).applying(to: before)
        XCTAssertEqual(edited.action(id)?.appearance, original.appearance)
        let detached = PackageSourceLifecycle.removing("app.spira.windows", from: edited)
        XCTAssertEqual(detached.action(id)?.appearance, original.appearance)
    }

    func testAggregateBudgetCountsSourcesDisabledOwnersAndCapturedAppearances() throws {
        let full = ExtensionIcon.svg(try paddedSVG(byteCount: 131_072))
        let one = ExtensionIcon.svg(try paddedSVG(byteCount: 131_072))
        var candidate = SpiraConfiguration.demo
        candidate.sourceEntries[0].package.manifest.icon = full
        candidate.sourceEntries[0].package.manifest.operations[0].icon = full
        candidate.sourceEntries[0].package.gestures[0].icon = full
        var binding = try XCTUnwrap(candidate.profiles[0].edges[.top]?.settings)
        binding.appearance = .init(icon: full)
        candidate.profiles[0].edges[.top] = .disabled(binding)
        var dial = try XCTUnwrap(candidate.profiles[0].dial)
        dial.appearance = .init(icon: full)
        candidate.profiles[0].dialOverride = .disabled(dial)
        var action = SpiraAction(id: "budget.preset", name: "Budget", configuration: .openURL("https://example.com"))
        action.appearance.icon = full
        candidate.savedActionPresets = (0..<3).map { index in
            var value = action; value.id = "budget.\(index)"
            return .init(id: value.id, name: "Budget", action: value)
        }
        try ConfigurationValidator.validate(candidate)
        _ = try ConfigurationSnapshot.encodeForStorage(candidate)
        // Eight physical occurrences fit exactly. Identical pixels still count each time.
        candidate.sourceEntries[0].package.manifest.operations[1].icon = one
        let source = try store(), before = try Data(contentsOf: source.fileURL)
        XCTAssertThrowsError(try source.commit(candidate, previous: source.snapshot())) { error in
            XCTAssertEqual((error as? ExtensionDiagnostic)?.code, "icon_budget_exceeded")
        }
        XCTAssertEqual(try Data(contentsOf: source.fileURL), before)
        XCTAssertEqual(source.snapshot(), .demo)
    }

    private func paddedSVG(byteCount: Int) throws -> ExtensionSVGIcon {
        let base = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M0 0"/><!-- --></svg>"#
        return try .init(source: base.replacingOccurrences(of: "<!-- -->", with: "<!--" + String(repeating: "x", count: byteCount - base.utf8.count + 1) + "-->"))
    }

    func testRejectedPNGEditPreservesStoredConfiguration() async throws {
        let source = try store()
        let original = try Data(contentsOf: source.fileURL)
        XCTAssertThrowsError(try JSONDecoder().decode(ExtensionIcon.self, from: Data(#"{"type":"png","data":"","rendering":"original"}"#.utf8)))
        XCTAssertThrowsError(try ExtensionSVGIcon(source: "<svg/>"))
        XCTAssertEqual(try Data(contentsOf: source.fileURL), original)
        XCTAssertEqual(source.snapshot(), .demo)
    }
    func testCurrentIconsRoundTripAndUnsupportedVersionsDoNotRewriteDisk() async throws {
        let current = SpiraConfiguration.demo
        let bytes = try JSONEncoder().encode(current)
        XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: bytes), current)
        var config = current; try config.fixtureAction(0) { $0.icon = try XCTUnwrap(package().manifest.operations[0].icon) }
        XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: JSONEncoder().encode(config)), config)
        var document = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        document["schemaVersion"] = SpiraConfiguration.currentSchemaVersion + 1
        let old = try JSONSerialization.data(withJSONObject: document)
        let source = try store(); try old.write(to: source.fileURL, options: .atomic)
        XCTAssertNotNil(ConfigurationStore(fileURL: source.fileURL).loadError)
        XCTAssertEqual(try Data(contentsOf: source.fileURL), old)
    }
}
