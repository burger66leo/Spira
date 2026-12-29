import XCTest
import SpiraExtensionKit

@MainActor final class GestureParameterServiceTests: XCTestCase {
    func testSDKReportsAppDisabledStateAndCanReenableRetainedBehavior() async throws {
        let store = try store(), service = GestureConfigurationTestHarness(store: store)
        let read = service.handle(.init(operation: .describeGesture, gesture: .init(profileID: "example", edge: "bottom")))
        XCTAssertEqual(read.gesture?.profileGestureMode, .inherit)
        XCTAssertEqual(read.gesture?.profileApplicationID, "com.example.target")
        let original = store.snapshot()
        let disabled = try GestureConfigurationCommand.disable(profileID: "example", edge: .bottom).applying(to: original)
        let description = try GestureConfigurationService.describe(.init(profileID: "example", edge: "bottom"), in: disabled)
        XCTAssertEqual(description.profileGestureMode, .disabled)
        XCTAssertFalseValue(description.isInherited)
        XCTAssertFalseValue(disabled.resolvedGestures(for: "com.example.target").contains { $0.binding.startRegion == .bottom })
        let enabled = try GestureConfigurationCommand.enable(profileID: "example", edge: .bottom).applying(to: disabled)
        let restored = try GestureConfigurationService.describe(.init(profileID: "example", edge: "bottom"), in: enabled)
        XCTAssertEqual(restored.profileGestureMode, .custom)
        XCTAssertEqual(restored.values["speed"], read.gesture?.values["speed"])
        XCTAssertThrowsError(try GestureConfigurationCommand.patch(profileID: "example", edge: .bottom,
            parameters: .init(values: [.isEnabled: .boolean(true)]), presentation: nil, valueMapping: nil).applying(to: disabled))

    }

    func testPresentationMutationPreservesCommandGeometryAndExecutionPolicy() throws {
        let configuration = SpiraConfiguration.demo
        let original = try GestureConfigurationService.describe(.init(profileID: "default", edge: "top"), in: configuration)
        let changed = try GestureConfigurationService.applying(.init(profileID: "default", edge: "top", presentation: .rail), to: configuration)
        let described = try GestureConfigurationService.describe(.init(profileID: "default", edge: "top"), in: changed)
        XCTAssertEqual(described.behaviorContract?.presentation, .rail)
        XCTAssertEqual(described.behaviorContract?.route, original.behaviorContract?.route)
        XCTAssertEqual(described.behaviorContract?.commitPolicy, original.behaviorContract?.commitPolicy)
        XCTAssertNotNil(described.stageLayout)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        XCTAssertEqual(try encoder.encode(described.stageLayout), try encoder.encode(original.stageLayout))
        XCTAssertNoThrow(try GestureConfigurationService.applying(.init(profileID: "default", edge: "bottom", presentation: .regions), to: configuration))
        try ConfigurationValidator.validate(changed)
    }

    func testSizeEditsKeepTemplateSourceAndActionsUntilExplicitConversion() async throws {
        let store = try store()
        let original = try XCTUnwrap(store.snapshot().defaultProfile.gestureBindings.first { $0.id == "bottom" })
        let actions = store.snapshot().actions
        let candidate = try GestureConfigurationService.applying(.init(profileID: "default", edge: "bottom",
            parameters: .init(values: [.regionDepth: .number(0.1), .regionSpan: .number(0.4), .hapticEnabled: .boolean(false)])), to: store.snapshot())
        let edited = try XCTUnwrap(candidate.defaultProfile.gestureBindings.first { $0.id == "bottom" })
        XCTAssertEqual(edited.authoredOrigin, original.authoredOrigin)
        XCTAssertEqual(edited.triggerSize, .init(depth: 0.1, length: 0.4))
        XCTAssertEqual(edited.referencedActionIDs, original.referencedActionIDs)
        XCTAssertEqual(candidate.actions, actions)
        try ConfigurationValidator.validate(candidate)
        try store.commit(candidate, previous: store.snapshot())
        let model = SettingsFeatureModel(dependencies: .init(load: { store.snapshot() }, configurationAccess: .memory(load: { store.snapshot() }, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous
                try store.commit(next, previous: previous)
            }), chooseApplication: { nil }))
        await model.requestNavigation(.gesture("bottom"))
        XCTAssertTrueValue(await model.convertToCustom(edited, profileID: model.selectedProfileID))
        let custom = try XCTUnwrap(model.selectedGesture)
        XCTAssertEqual(custom.triggerSize, edited.triggerSize)
        XCTAssertTrue(Set(custom.referencedActionIDs).isDisjoint(with: edited.referencedActionIDs))
    }

    private func store() throws -> ConfigurationStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let store = ConfigurationStore(fileURL: directory.appendingPathComponent("config.json"))
        var configuration = store.snapshot()
        configuration.profiles.append(.init(id: "example", bundleIdentifier: "com.example.target",
            dial: nil, gestureBindings: [], isEnabled: true))
        try store.commit(configuration, previous: store.snapshot())
        return store
    }
    func testContinuousParametersRejectWithoutChangingWindowBinding() async throws {
        let store = try store(), service = GestureConfigurationTestHarness(store: store), before = store.snapshot()
        for parameter in [GestureParameterID.speed, .neutralDistance] {
            let response = service.handle(.init(operation: .tuneGesture, gesture: .init(profileID: "default", edge: "bottom", parameters: .init(values: [parameter: .number(0.2)]), preview: true)))
            XCTAssertFalseValue(response.success)
            XCTAssertEqual(response.diagnostic?.code, "parameter_not_applicable")
            XCTAssertEqual(store.snapshot(), before)
        }
    }
    func testDescribeAndPreviewDoNotMaterializeInheritedBinding() async throws {
        let store = try store(), service = GestureConfigurationTestHarness(store: store), before = store.snapshot()
        let target = GestureControlTarget(profileID: "example", edge: "bottom")
        let described = service.handle(.init(operation: .describeGesture, gesture: target))
        XCTAssertTrueValue(described.success); XCTAssertTrueValue(described.gesture!.isInherited)
        let preview = service.handle(.init(operation: .tuneGesture, gesture: .init(profileID: "example", edge: "bottom",
            parameters: .init(values: [.hapticEnabled: .boolean(false)]), preview: true)))
        XCTAssertTrueValue(preview.success); XCTAssertFalseValue(preview.changedPaths.isEmpty)
        XCTAssertFalseValue(preview.gesture!.isInherited)
        XCTAssertEqual(preview.revision, described.revision)
        XCTAssertEqual(store.snapshot(), before)
    }
    func testOffCenterParameterIsRejectedWithoutChangingStorage() async throws {
        let store = try store(), service = GestureConfigurationTestHarness(store: store), before = store.snapshot()
        let response = service.handle(.init(operation: .tuneGesture, gesture: .init(profileID: "example", edge: "bottom", parameters: .init(values: [.regionCenter: .number(0.7)]), preview: true)))
        XCTAssertFalseValue(response.success)
        XCTAssertEqual(response.diagnostic?.code, "parameter_not_applicable")
        XCTAssertEqual(store.snapshot(), before)
    }
    func testTuneUsesRevisionAndChangesOnlySelectedOverrideWithoutLosingTemplate() async throws {
        let store = try store(), service = GestureConfigurationTestHarness(store: store)
        let original = store.snapshot()
        let read = service.handle(.init(operation: .describeGesture, gesture: .init(profileID: "example", edge: "bottom")))
        let target = GestureControlTarget(profileID: "example", edge: "bottom", parameters: .init(values: [.regionDepth: .number(0.1), .armingSeconds: .number(0.1), .hapticEnabled: .boolean(false)]))
        let missing = service.handle(.init(operation: .tuneGesture, gesture: target))
        XCTAssertEqual(missing.diagnostic?.code, "revision_required")
        let applied = service.handle(.init(operation: .tuneGesture, expectedRevision: read.revision, gesture: target))
        XCTAssertTrueValue(applied.success)
        XCTAssertEqual(store.snapshot().defaultProfile, original.defaultProfile)
        let override = try XCTUnwrap(store.snapshot().profiles.first { $0.id == "example" }?.gestureBindings.first)
        XCTAssertEqual(override.authoredOrigin, original.defaultProfile.gestureBindings.first { $0.id == "bottom" }?.authoredOrigin)
        XCTAssertEqual(override.triggerSize.depth, 0.1)
        XCTAssertEqual(override.armingSeconds, 0.1); XCTAssertFalseValue(override.hapticEnabled)
        XCTAssertEqual(service.handle(.init(operation: .tuneGesture, expectedRevision: read.revision, gesture: target)).diagnostic?.code, "stale_revision")
    }
    func testInvalidPatchAndGeometryFailAtomicallyWithStructuredPaths() async throws {
        let store = try store(), service = GestureConfigurationTestHarness(store: store), before = store.snapshot()
        let cases: [(GestureParameterPatch, String)] = [
            (.init(values: [.speed: .number(1)]), "parameter_not_applicable"),
            (.init(values: [.hapticEnabled: .number(1)]), "parameter_type_mismatch"),
            (.init(values: [.armingSeconds: .number(2)]), "parameter_out_of_range"),
            (.init(values: [.regionCenter: .number(0.5)]), "parameter_not_applicable")
        ]
        for (patch, code) in cases {
            let response = service.handle(.init(operation: .tuneGesture, gesture: .init(profileID: "default", edge: "top", parameters: patch, preview: true)))
            XCTAssertFalseValue(response.success); XCTAssertEqual(response.diagnostic?.code, code)
            XCTAssertFalseValue(response.diagnostic!.path.isEmpty)
            XCTAssertEqual(store.snapshot(), before)
        }
    }
}
