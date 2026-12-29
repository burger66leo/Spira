import SpiraExtensionIO
import XCTest
import SpiraExtensionKit

@MainActor final class NativeWindowContractTests: XCTestCase {
    func testFillRestoreCustomizationKeepsFullScreenTemplateIndependent() throws {
        let definitions = (try! GestureSourceAdapter.definitions(from: AppPackageResources.windows, locale: "en"))
        for retired in ["insetFocus", "reading", "wideSplit"] {
            XCTAssertNil(definitions.first { $0.reference.gestureID == retired })
            XCTAssertNil(AppPackageResources.initialGestures.first { $0.reference.source.packageID == "app.spira.windows" && $0.reference.gestureID == retired })
        }
        let fill = try XCTUnwrap(definitions.first { $0.reference.gestureID == "size" })
        let focus = try XCTUnwrap(definitions.first { $0.reference.gestureID == "focus" })
        guard case .staged(let fillStages) = fill.interaction.operation,
              case .staged(let focusStages) = focus.interaction.operation else { return XCTFail("Expected stages") }
        XCTAssertEqual(fillStages.count, 1)
        XCTAssertEqual(fillStages.first?.negativeActionID, "window.restore")
        XCTAssertEqual(fillStages.first?.positiveActionID, "window.fill")
        XCTAssertEqual(focusStages.count, 2)
        var configuration = SpiraConfiguration.demo
        func edits() -> GestureSourceEdits {
            .init(configuration: configuration, profileID: AppProfile.defaultID,
                  gestures: configuration.defaultProfile.gestureBindings, definitions: definitions)
        }
        let gestureIndex = try XCTUnwrap(configuration.profiles[0].gestureBindings.firstIndex { $0.id == "left" })
        configuration = try XCTUnwrap(edits().applyGesture(fill.reference, to: configuration.profiles[0].gestureBindings[gestureIndex]))
        configuration = try XCTUnwrap(edits().convertToCustom(configuration.profiles[0].gestureBindings[gestureIndex]))
        let custom = configuration.profiles[0].gestureBindings[gestureIndex]
        let fillID = try XCTUnwrap(custom.positiveActionIDs.first)
        XCTAssertNotEqual(fillID, "window.fill")
        let actionIndex = try XCTUnwrap(configuration.actions.firstIndex { $0.id == fillID })
        configuration.fixtureAction(actionIndex) { $0.configuration = .windowLayout(.init(width: 1, height: 1, horizontal: .center, vertical: .center, margin: 24)) }
        try ConfigurationValidator.validate(configuration)
        XCTAssertEqual(configuration.actions.first { $0.id == "default.right.window.fill" }?.configuration, .windowCommand(.fillScreen))
        XCTAssertEqual(focus.actions.first { $0.id == "window.fill" }?.configuration, .windowCommand(.fillScreen))
        XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: JSONEncoder().encode(configuration)), configuration)
    }

    func testOnlyNativeWindowReferencesResolve() async {
        XCTAssertNil(AppPackageResources.initialGestures.first { $0.reference.source.packageID == "spira.rectangle" })
        XCTAssertTrueValue((try! GestureSourceAdapter.definitions(from: AppPackageResources.windows, locale: "en")).allSatisfy { $0.actions.allSatisfy { $0.configuration.nativeWindowRequest != nil } })
    }
    func testHorizontalStarterMovesFromTwoThirdsThroughHalfToThirdOnEachSide() async throws {
        let definition = try XCTUnwrap((try! GestureSourceAdapter.definitions(from: AppPackageResources.windows, locale: "en")).first { $0.reference.gestureID == "split" })
        guard case .staged(let selection) = definition.interaction.operation else { return XCTFail("Expected stages") }
        XCTAssertEqual(selection.map(\.negativeActionID), ["window.leftTwoThirds", "window.leftHalf", "window.leftThird"])
        XCTAssertEqual(selection.map(\.positiveActionID), ["window.rightTwoThirds", "window.rightHalf", "window.rightThird"])
        let binding = try XCTUnwrap(SpiraConfiguration.demo.defaultProfile.gestureBindings.first { $0.id == "top" })
        XCTAssertEqual(binding.negativeActionIDs, selection.map(\.negativeActionID))
        XCTAssertEqual(binding.positiveActionIDs, selection.map(\.positiveActionID))
    }

    func testNewWindowPresetsApplyWithLocalizedActionsAndCompleteRecipes() async throws {
        for identifier in ["quarters", "centerSizes", "centerPosition", "focus", "verticalSplit"] {
            let definition = try XCTUnwrap((try! GestureSourceAdapter.definitions(from: AppPackageResources.windows, locale: "en")).first { $0.reference.gestureID == identifier })
            XCTAssertTrueValue(definition.actions.allSatisfy { $0.title?["en"] != nil && $0.isConfigured })
            let binding = GestureBinding(id: "fixture", startRegion: definition.axis == .vertical ? .left : .top,
                fingerCount: 1, triggerSize: .init(depth: 0.1, length: 0.8), axis: definition.axis!,
                interaction: .staged([.init(negativeActionID: "", positiveActionID: "")]), armingSeconds: 0,
                isEnabled: true, hapticEnabled: false, freezePointer: false)
            var applied = binding
            applied.fixtureTemplate(definition.reference)
            XCTAssertEqual(applied.interaction, definition.interaction)
            let ids = Set(definition.actions.map(\.id))
            XCTAssertTrueValue(applied.referencedActionIDs.allSatisfy { ids.contains($0) })
        }
    }

    @MainActor func testNewPresetsPersistThroughTheSettingsTemplateFlow() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConfigurationStore(fileURL: root.appendingPathComponent("config.json"))
        let model = SettingsFeatureModel(dependencies: .init(load: { store.snapshot() }, configurationAccess: .memory(load: { store.snapshot() }, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous
                try store.commit(next, previous: previous)
            }),
            chooseApplication: { nil }))
        for identifier in ["quarters", "centerSizes", "centerPosition", "focus", "verticalSplit"] {
            let definition = try XCTUnwrap((try! GestureSourceAdapter.definitions(from: AppPackageResources.windows, locale: "en")).first { $0.reference.gestureID == identifier })
            let edge = definition.axis == .vertical ? "left" : "top"
            await model.requestNavigation(.gesture(edge))
            await model.applyGesture(definition.reference, to: try XCTUnwrap(model.selectedGesture), profileID: model.selectedProfileID)
            XCTAssertEqual(model.selectedGesture?.authoredOrigin, definition.reference.origin)
            let applied = try XCTUnwrap(model.selectedGesture)
            let mapping = Dictionary(zip(definition.interaction.actionIDs, applied.interaction.actionIDs), uniquingKeysWith: { first, _ in first })
            XCTAssertEqual(applied.interaction, definition.interaction.remappingActions(mapping).editableCopy)
            for original in definition.actions {
                XCTAssertEqual(model.configuration.action(mapping[original.id] ?? "")?.configuration, original.configuration)
            }
            let reloaded = ConfigurationStore(fileURL: store.fileURL).snapshot()
            XCTAssertEqual(reloaded, model.configuration)
            XCTAssertTrueValue(Set(applied.referencedActionIDs).isDisjoint(with: Set(definition.actions.map(\.id))))
        }
    }

    func testProcessLifetimeTokenUsesStablePublicProcessIdentity() async throws {
        let start = try XCTUnwrap(NativeWindowAccess.processStart(getpid()))
        XCTAssertEqual(NativeWindowAccess.processStart(getpid()), start)
        XCTAssertNil(NativeWindowAccess.processStart(-1))
        XCTAssertNil(NativeWindowAccess.live.focused(getpid()))
    }
    func testNativeReceiptsDistinguishConstraintsAndUnverifiedPlacement() async {
        XCTAssertEqual(NativeWindowActionExecutor.result(.constrained).receipt, .init(status: .failed, diagnosticCode: "window.constrained"))
        XCTAssertEqual(NativeWindowActionExecutor.result(.expired).receipt, .init(status: .failed, diagnosticCode: "window.unverified"))
        XCTAssertEqual(NativeWindowActionExecutor.result(.noHistory).receipt, .init(status: .unavailable, diagnosticCode: "window.noHistory"))
        XCTAssertEqual(NativeWindowActionExecutor.result(.success), .success)
    }
    func testNewDefaultsAndNativePackageRoundTrip() async throws {
        let native = AppPackageResources.windows
        XCTAssertEqual(native.manifest.id, "app.spira.windows")
        XCTAssertEqual(native.manifest.formatVersion, 17)
        XCTAssertEqual(ExtensionPackageValidator.validate(native), [])
        let definitions = try GestureSourceAdapter.definitions(from: native, locale: "zh-Hant")
        XCTAssertTrueValue(definitions.flatMap(\.actions).allSatisfy { $0.configuration.nativeWindowRequest != nil && $0.isConfigured })
        for action in definitions.flatMap(\.actions) {
            XCTAssertEqual(try JSONDecoder().decode(ActionConfiguration.self, from: JSONEncoder().encode(action.configuration)), action.configuration)
        }
        let config = SpiraConfiguration.demo
        XCTAssertTrueValue(config.actions.filter { $0.id.hasPrefix("window.") }.allSatisfy { $0.configuration.nativeWindowRequest != nil })
        XCTAssertEqual(config.defaultProfile.gestureBindings[0].authoredOrigin?.packageID, "app.spira.windows")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConfigurationStore(fileURL: root.appendingPathComponent("config.json"))
        try store.commit(config, previous: store.snapshot())
        XCTAssertEqual(ConfigurationStore(fileURL: store.fileURL).snapshot(), config)
        let installed = try GestureSourceAdapter.definitions(from: native, locale: "zh-Hant")
        let model = SettingsFeatureModel(dependencies: .init(load: store.snapshot, configurationAccess: .memory(load: store.snapshot, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous
                try store.commit(next, previous: previous)
            }),
            chooseApplication: { nil }, contentCatalog: { config, locale, _ in try .fixture(configuration: config, locale: locale, gestures: installed) }))
        await model.applyGesture(installed[0].reference, to: try XCTUnwrap(model.gestures.first { $0.id == "top" }), profileID: model.selectedProfileID)
        let expected = store.snapshot()
        XCTAssertNotNil(expected.defaultProfile.gestureBindings[0].origin)
        try ConfigurationValidator.validate(expected)
        XCTAssertEqual(ConfigurationStore(fileURL: store.fileURL).snapshot(), expected)
        let backup = try ConfigurationSnapshot.encodeForStorage(expected)
        XCTAssertEqual(try ConfigurationRecovery.candidate(backup), expected)
        XCTAssertEqual(store.snapshot(), expected)
    }
    func testEveryPreviousDocumentVersionRejects() async throws {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(SpiraConfiguration.demo)) as? [String: Any])
        for version in 0..<SpiraConfiguration.currentSchemaVersion {
            object["schemaVersion"] = version
            XCTAssertThrowsError(try JSONDecoder().decode(SpiraConfiguration.self, from: JSONSerialization.data(withJSONObject: object)))
        }
    }
}
