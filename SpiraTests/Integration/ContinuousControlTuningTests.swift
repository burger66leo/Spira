import XCTest
import SpiraExtensionKit

@MainActor final class ContinuousControlTuningTests: XCTestCase {
    private func frame(_ x: Double, _ time: Double, lifted: Bool = false) -> TouchFrame {
        .init(deviceID: 1, time: time, fingers: [.init(id: 1, x: x, y: 0.01, state: lifted ? 5 : 4)])
    }
    /// Isolated arithmetic fixture for the deferred scalar implementation; it is not a product route.
    private var binding: GestureBinding {
        var value = SpiraConfiguration.demo.defaultProfile.gestureBindings.first { $0.id == "bottom" }!
        value.interaction = .continuous(.init(actionID: "control.volume")); value.editingPolicy = .unrestricted
        value.tuning = .init()
        return value
    }
    private var fixtureActions: [SpiraAction] {
        SpiraConfiguration.demo.actions + [.init(id: "control.volume", name: "Volume", icon: "speaker", configuration: .volume)]
    }
    private func delta(travel: Double, tuning: ContinuousControlTuning, neutralDistance: Double = ContinuousControlTuning.standardNeutralDistance) -> Double? {
        var candidate = binding
        var local = tuning; local.neutralDistance = neutralDistance
        candidate.setContinuousTuning(local)
        let session = TrackGestureSession()
        _ = session.process(frame(0.5, 0), candidates: [.init(binding: candidate, actions: fixtureActions)!])
        if case .continuous(_, let delta, _)? = session.process(frame(0.5 + travel, 0.01)) { return delta }
        return nil
    }

    func testStoredSafeZoneMatchesResolvedRadiusAndRejectsRetiredValues() async throws {
        XCTAssertEqual(binding.neutralDistance, 0.1)
        XCTAssertEqual(binding.motionThreshold, binding.neutralDistance)
        for radius in [0.1, 0.2, 0.29] {
            var candidate = binding; candidate.tuning!.neutralDistance = radius
            XCTAssertEqual(candidate.motionThreshold, radius)
            let snapshot = try XCTUnwrap(candidate.resolvedSnapshot)
            for distance in [-0.7, -radius, 0, radius, 0.7] {
                XCTAssertEqual(candidate.normalizedContinuousDelta(for: distance),
                    snapshot.normalizedContinuousDelta(for: distance))
            }
        }
        for radius in [0, 0.03, 0.099, 0.3] {
            var configuration = SpiraConfiguration.demo
            let index = try XCTUnwrap(configuration.profiles[0].gestureBindings.firstIndex { $0.id == "bottom" })
            configuration.profiles[0].fixtureGesture(index) { $0 = binding }
            configuration.profiles[0].fixtureGesture(index) { $0.tuning!.neutralDistance = radius }
            configuration.profiles[0].fixtureGesture(index) { $0.localActions = fixtureActions }
            configuration.fixtureConstructOwners()
            let data = try JSONEncoder().encode(configuration)
            XCTAssertThrowsError(try JSONDecoder().decode(SpiraConfiguration.self, from: data))
            XCTAssertThrowsError(try ConfigurationValidator.validate(configuration))
        }
    }
    func testEditorAndRuntimeUseSameValidityAndInitialOffsetRules() async throws {
        for travel in [0.05, 0.15, 0.25, -0.25, .nan, .infinity] {
            for offset in [0.0, 0.2, -0.1, .nan] {
                let snapshot = try XCTUnwrap(binding.resolvedSnapshot)
                XCTAssertEqual(binding.normalizedContinuousDelta(for: travel, initialOffset: offset),
                    snapshot.normalizedContinuousDelta(for: travel, initialOffset: offset))
            }
        }
        XCTAssertEqual(binding.normalizedContinuousDelta(for: 0.2, initialOffset: 0.2), 0)
        var invalid = binding
        invalid.tuning = .init(fullRangeDistance: 0.05)
        XCTAssertEqual(invalid.normalizedContinuousDelta(for: 0.3), 0)
        XCTAssertEqual(try XCTUnwrap(invalid.resolvedSnapshot).normalizedContinuousDelta(for: 0.3), 0)
    }
    func testActivationHasNoValueJumpAndSpeedScalesOnlyPostActivationTravel() async throws {
        XCTAssertEqual(binding.normalizedContinuousDelta(for: 0.1), 0, accuracy: 0.000001)
        XCTAssertEqual(binding.normalizedContinuousDelta(for: -0.1), 0, accuracy: 0.000001)
        let standard = try XCTUnwrap(delta(travel: 0.2, tuning: .init()))
        let slow = try XCTUnwrap(delta(travel: 0.2, tuning: .init(fullRangeDistance: 1)))
        let fast = try XCTUnwrap(delta(travel: 0.2, tuning: .init(fullRangeDistance: 0.275)))
        XCTAssertEqual(standard, 0.1, accuracy: 0.000001)
        XCTAssertEqual(slow, standard * 0.55, accuracy: 0.000001)
        XCTAssertEqual(fast, standard * 2, accuracy: 0.000001)
        XCTAssertEqual(try XCTUnwrap(delta(travel: -0.2, tuning: .init())), -standard, accuracy: 0.000001)
    }

    func testVolumePresetsPreserveActivationAndOtherTriggerSettings() async throws {
        let slow = ContinuousResponsePreset.slow.applying(to: .init(), isVolume: true)
        let standard = ContinuousResponsePreset.standard.applying(to: slow, isVolume: true)
        let fast = ContinuousResponsePreset.fast.applying(to: slow, isVolume: true)
        XCTAssertNotNil(delta(travel: 0.15, tuning: slow))
        let slowDelta = try XCTUnwrap(delta(travel: 0.25, tuning: slow))
        let standardDelta = try XCTUnwrap(delta(travel: 0.25, tuning: standard))
        let fastDelta = try XCTUnwrap(delta(travel: 0.25, tuning: fast))
        XCTAssertLessThan(slowDelta, standardDelta)
        XCTAssertEqual(slowDelta, try XCTUnwrap(delta(travel: 0.25, tuning: .init(fullRangeDistance: 1))) / 2, accuracy: 0.000001)
        XCTAssertEqual(fastDelta, standardDelta * 2, accuracy: 0.000001)
        var original = binding
        original.armingSeconds = 0.15
        original.hapticEnabled = false
        original.freezePointer = false
        var edited = original
        edited.setContinuousTuning(slow)
        XCTAssertEqual(edited.startRect, original.startRect)
        XCTAssertEqual(edited.armingSeconds, original.armingSeconds)
        XCTAssertEqual(edited.hapticEnabled, original.hapticEnabled)
        XCTAssertEqual(edited.freezePointer, original.freezePointer)
        XCTAssertEqual(edited.authoredOrigin, original.authoredOrigin)
        XCTAssertEqual(ContinuousResponsePreset.matching(slow, isVolume: true), .slow)
        XCTAssertEqual(ContinuousResponsePreset.matching(.init(fullRangeDistance: 2), isVolume: true), .slow)
        for preset in ContinuousResponsePreset.allCases {
            var safe = original
            safe.tuning!.neutralDistance = 0.23
            safe.setContinuousTuning(preset.applying(to: safe.tuning!, isVolume: true))
            XCTAssertEqual(safe.neutralDistance, 0.23)
        }
    }

    func testWideDeveloperRegionStartsWithoutAnInitialVolumeJump() async throws {
        for direction in [-1.0, 1.0] {
            var candidate = binding
            candidate.triggerSize = .init(depth: 0.08, length: 0.25)
            let session = TrackGestureSession()
            let start = 0.5 + direction * 0.12
            XCTAssertNil(session.process(frame(start, 0), candidates: [.init(binding: candidate, actions: fixtureActions)!]))
            guard case .continuous(_, let value, _)? = session.process(frame(start + direction * 0.002, 0.01)) else {
                return XCTFail("Expected control from the configured outer start area")
            }
            XCTAssertEqual(value, direction * 0.002, accuracy: 0.000001)
        }
    }

    func testStartDistanceIsIndependentOfSpeedAndNeutralReleaseRestores() async throws {
        XCTAssertNil(delta(travel: 0.15, tuning: .init(fullRangeDistance: 0.275), neutralDistance: 0.2))
        XCTAssertEqual(try XCTUnwrap(delta(travel: 0.22, tuning: .init(), neutralDistance: 0.2)), 0.02, accuracy: 0.000001)
        var candidate = binding; candidate.tuning!.neutralDistance = 0.2
        let session = TrackGestureSession()
        _ = session.process(frame(0.5, 0), candidates: [.init(binding: candidate, actions: fixtureActions)!])
        _ = session.process(frame(0.75, 0.01))
        guard case .continuous(_, let value, _)? = session.process(frame(0.65, 0.02)) else { return XCTFail("Expected neutral update") }
        XCTAssertEqual(value, 0)
        guard case .finished(nil, false)? = session.process(frame(0.65, 0.03, lifted: true)) else { return XCTFail("Neutral release must restore") }
    }

    func testVolumeTemplateAvailableAndSpeedRejectedForWindow() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ConfigurationStore(fileURL: directory.appendingPathComponent("config.json"))
        XCTAssertTrue(AppPackageResources.initialGestures.contains { $0.reference.gestureID == "volume" })
        let service = GestureConfigurationTestHarness(store: store), before = store.snapshot()
        let result = service.handle(.init(operation: .tuneGesture, gesture: .init(profileID: "default", edge: "bottom", parameters: .init(values: [.speed: .number(0.75)]), preview: true)))
        XCTAssertFalseValue(result.success)
        XCTAssertEqual(store.snapshot(), before)
    }

    func testControlsRejectRemovedActivationFieldAndInvalidSpeed() async throws {
        let control = try JSONDecoder().decode(ContinuousControl.self, from: Data("{\"actionID\":\"volume\"}".utf8))
        XCTAssertEqual(control.actionID, "volume")
        for removed in ["0.2", "null"] {
            XCTAssertThrowsError(try JSONDecoder().decode(GestureBinding.self,
                from: Data("{\"activationDistance\":\(removed)}".utf8)))
            XCTAssertThrowsError(try JSONDecoder().decode(ContinuousControl.self,
                from: Data("{\"actionID\":\"volume\",\"fullRangeDistance\":0.55,\"activationDistance\":\(removed)}".utf8)))
        }
        var configuration = SpiraConfiguration.demo
        let index = configuration.profiles[0].gestureBindings.firstIndex { $0.id == "bottom" }!
        configuration.profiles[0].fixtureGesture(index) { $0.interaction = .continuous(.init(actionID: "control.volume")); $0.tuning = .init(fullRangeDistance: 0.05); $0.editingPolicy = .unrestricted }
        XCTAssertThrowsError(try ConfigurationValidator.validate(configuration))
        var custom = binding
        custom.editingPolicy = .unrestricted
        custom.setContinuousTuning(.init())
        XCTAssertTrue(custom.editingPolicy.allowsStructuralChanges)
        let original = custom
        custom.setContinuousTuning(.init(fullRangeDistance: .nan))
        XCTAssertEqual(custom, original)
    }
}

extension ContinuousControlTuningTests {
    func testReadProjectionsLeaveAuthoredAndUnavailableSourcesUntouched() throws {
        var unavailable = binding
        unavailable.origin = .init(packageID: "missing.package", packageVersion: "1.0.0", contentKind: .gesture, contentID: "missing")
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        for source in [binding, unavailable] {
            let before = try encoder.encode(source)
            _ = source.interaction; _ = source.mode; _ = source.stageCount
            _ = source.negativeActionIDs; _ = source.positiveActionIDs
            _ = source.continuousActionID; _ = source.fullRangeDistance
            _ = source.valueMapping; _ = source.valueMappingPolicy; _ = source.presentationChoices
            _ = source.resolvedGesture(actions: SpiraConfiguration.demo.actions)
            XCTAssertEqual(try encoder.encode(source), before)
            if source == unavailable { XCTAssertNotNil(source.origin) }
        }
        XCTAssertTrue(unavailable.isBehaviorAvailable)
        XCTAssertNotNil(unavailable.resolvedGesture(actions: SpiraConfiguration.demo.actions))
    }

    func testStructuralAndActionWritesRejectTemplateSourcesWithoutDetaching() throws {
        let configuration = SpiraConfiguration.demo
        for var source in configuration.defaultProfile.gestureBindings {
            let before = source
            XCTAssertThrowsError(try GestureCustomMutation.settingStageCount(2, in: source))
            if source.isScalarInteraction {
                XCTAssertThrowsError(try source.setActionID("other", at: .continuous))
            } else {
                XCTAssertThrowsError(try source.setActionID("other", at: .stage(0, negative: true)))
            }
            XCTAssertEqual(source, before)
        }
        var unavailable = binding
        unavailable.origin = .init(packageID: "missing.package", packageVersion: "1.0.0", contentKind: .gesture, contentID: "missing")
        let before = unavailable
        XCTAssertThrowsError(try GestureCustomMutation.settingStageCount(2, in: unavailable))
        unavailable.setContinuousTuning(.init(fullRangeDistance: 0.4))
        unavailable.setPresentation(.regions)
        XCTAssertEqual(unavailable.scope, before.scope)
        XCTAssertEqual(unavailable.origin, before.origin)
        XCTAssertEqual(unavailable.continuousTuning?.fullRangeDistance, 0.4)
    }

    func testCustomLayoutEditPreservesSourcePresentationAndNonLayoutSettings() throws {
        var original = SpiraConfiguration.demo.defaultProfile.gestureBindings[0]
        original.editingPolicy = .unrestricted
        original.setPresentation(.rail)
        let changed = try GestureCustomMutation.settingStageCount(4, in: original)
        XCTAssertTrue(changed.editingPolicy.allowsStructuralChanges)
        XCTAssertEqual(changed.interaction.presentation, .rail)
        XCTAssertEqual(changed.stageCount, 4)
        XCTAssertEqual(Array(changed.negativeActionIDs.prefix(original.stageCount)), original.negativeActionIDs)
        XCTAssertEqual(changed.negativeActionIDs.last, "")
        XCTAssertEqual(changed.triggerConfiguration, original.triggerConfiguration)
        XCTAssertEqual(changed.startRect, original.startRect)
        XCTAssertEqual(changed.armingSeconds, original.armingSeconds)
        XCTAssertEqual(changed.localActions, original.localActions)
        XCTAssertEqual(changed.hapticEnabled, original.hapticEnabled)
        XCTAssertEqual(changed.freezePointer, original.freezePointer)
        XCTAssertEqual(original.stageCount, 3)
    }
}

final class GestureOperationTests: XCTestCase {
    func testMaterializedAuthoringConstraintsRemainDistinctFromStoredTemplateIdentity() throws {
        let template = SpiraConfiguration.demo.defaultProfile.gestureBindings[0]
        var custom = template
        custom.interaction = template.interaction.editableCopy; custom.editingPolicy = .unrestricted
        var authoredCopy = custom
        authoredCopy.armingSeconds = 0.2
        var unavailable = template
        unavailable.origin = .init(packageID: "missing.package", packageVersion: "1.0.0", contentKind: .gesture, contentID: "missing")
        let inputs = [template, custom, authoredCopy, unavailable]
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let before = try inputs.map { try encoder.encode($0) }
        for (index, binding) in inputs.enumerated() {
            let capabilities = InteractionEditingCapabilities(binding: binding)
            XCTAssertTrue(capabilities.available)
            XCTAssertEqual(capabilities.requiresCustomCopy, index == 0 || index == 3)
            XCTAssertEqual(capabilities.commands, index == 1 || index == 2)
            XCTAssertEqual(capabilities.convertSource, index == 0 || index == 3)
            XCTAssertEqual(capabilities.operations.isEmpty, index == 0 || index == 3)
            XCTAssertEqual(InteractionEditingCapabilities.allowsActionComposition(.stage(0, negative: false), in: binding), index == 1 || index == 2)
            XCTAssertFalse(InteractionEditingCapabilities.allowsActionComposition(.template("missing"), in: binding))
            XCTAssertFalse(InteractionEditingCapabilities.allowsActionComposition(.dial(nil), in: binding))
            XCTAssertFalse(InteractionEditingCapabilities.allowsTapComposition(binding))
            XCTAssertNil(GestureOperation.tap.preparing(binding))
        }
        XCTAssertEqual(try inputs.map { try encoder.encode($0) }, before)
    }
    func testAuthoredAndUnavailableRecipesCannotBeChangedThroughOperationPicker() {
        var binding = SpiraConfiguration.demo.defaultProfile.gestureBindings[0]
        for operation in GestureOperation.allCases { XCTAssertNil(operation.preparing(binding)) }
        binding.origin = .init(packageID: "missing.package", packageVersion: "1.0.0", contentKind: .gesture, contentID: "missing")
        for operation in GestureOperation.allCases { XCTAssertNil(operation.preparing(binding)) }
    }
    func testContinuousCanBePreparedWhileTapRemainsDeferred() throws {
        var configuration = SpiraConfiguration.demo
        var original = configuration.defaultProfile.gestureBindings[0]
        original.editingPolicy = .unrestricted
        configuration.profiles[0].storeGesture(original)
        configuration.fixtureConstructOwners()
        let current = try XCTUnwrap(configuration.profiles[0].gestureBindings.first { $0.startRegion == .top })
        XCTAssertNotNil(GestureOperation.continuous.preparing(current))
        XCTAssertNil(GestureOperation.tap.preparing(current))
        XCTAssertNil(GestureOperation.stages.preparing(current))
        try ConfigurationValidator.validate(configuration)
    }
    func testTapPlacementRejectsActionWithoutChangingConfiguration() throws {
        let configuration = SpiraConfiguration.demo
        let placement = ActionPlacement(profileID: AppProfile.defaultID, region: .bottom, slot: .tap(nil))
        let action = SpiraAction(name: "Website", icon: "link", configuration: .openURL("https://example.com"))
        XCTAssertFalse(placement.accepts(action))
        XCTAssertThrowsError(try configuration.settingAction(action, at: placement))
    }

}
