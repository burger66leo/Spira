import XCTest
import SpiraExtensionKit

final class ProfileResolutionTests: XCTestCase {
    func testNativeRotationEligibilityUsesTheSameEffectiveDialAsExecution() throws {
        var configuration = SpiraConfiguration.demo
        configuration.profiles.append(.init(id: "rotation-test", bundleIdentifier: "test.rotation",
            dial: nil, gestureBindings: [], isEnabled: true))
        let index = configuration.profiles.count - 1
        func eligible() -> NativeRotationEligibility { ConfigurationResolver.nativeRotationEligibility(configuration) }
        XCTAssertTrue(eligible().allows("test.rotation"))
        XCTAssertTrue(eligible().allows("other.app"))
        XCTAssertFalse(eligible().allows(nil))
        configuration.profiles[index].setDialEnabled(false)
        XCTAssertFalse(eligible().allows("test.rotation"))
        XCTAssertTrue(eligible().allows("other.app"))
        configuration.profiles[index].isEnabled = false
        XCTAssertTrue(eligible().allows("test.rotation")) // Inactive Profile falls back to Global.
        configuration.profiles[index].isEnabled = true
        configuration.profiles[index].dialOverride = .custom(.init(actionIDs: []))
        XCTAssertFalse(eligible().allows("test.rotation"))
        configuration.profiles[index].dialOverride = .inherit
        configuration.profiles[0].fixtureDial { dial in
            for i in dial.localActions.indices { dial.localActions[i].isEnabled = false }
        }
        XCTAssertFalse(eligible().allows("test.rotation"))
        XCTAssertFalse(eligible().allows("other.app"))
        configuration.profiles[0].isEnabled = false
        XCTAssertFalse(eligible().allows("other.app"))
    }

    func testTriggerSizeTracksWholeEdgeOwnership() throws {
        let original = SpiraConfiguration.withSampleAppDials
        let safari = original.profiles[1].id
        func size(_ configuration: SpiraConfiguration, _ id: String) throws -> EdgeTriggerSize {
            try XCTUnwrap(ConfigurationResolver.resolve(configuration, mode: .inspect(target: .profile(id)))
                .edges.first { $0.binding.startRegion == .top }).binding.triggerSize
        }
        func editGlobal(_ configuration: SpiraConfiguration, length: Double) throws -> SpiraConfiguration {
            try GestureConfigurationCommand.patch(profileID: AppProfile.defaultID, edge: .top,
                parameters: .init(values: [.regionSpan: .number(length)]), presentation: nil, valueMapping: nil).applying(to: configuration)
        }
        let widened = try editGlobal(original, length: 0.4)
        XCTAssertEqual(try size(widened, safari).length, 0.4)
        let local = try GestureConfigurationCommand.enable(profileID: safari, edge: .top).applying(to: widened)
        let changed = try editGlobal(local, length: 0.3)
        XCTAssertEqual(try size(changed, safari).length, 0.4)
        XCTAssertEqual(try size(changed, AppProfile.defaultID).length, 0.3)
        let inherited = try GestureConfigurationCommand.inherit(profileID: safari, edge: .top).applying(to: changed)
        let reopened = try ConfigurationRecovery.candidate(ConfigurationSnapshot.encodeForStorage(inherited))
        XCTAssertNil(reopened.profiles[1].edges[.top])
        XCTAssertEqual(try size(reopened, safari).length, 0.3)
    }

    func testOldConfigurationVersionIsRejectedWithoutConversion() throws {
        let encoded = try JSONEncoder().encode(SpiraConfiguration.demo)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        json["schemaVersion"] = 2
        XCTAssertThrowsError(try JSONDecoder().decode(SpiraConfiguration.self, from: JSONSerialization.data(withJSONObject: json)))
    }
    func testGlobalSizeEditRejectsConflictWithAnInheritedAppEdge() throws {
        let original = SpiraConfiguration.withSampleAppDials
        let id = original.profiles[1].id
        let custom = try GestureConfigurationCommand.patch(profileID: id, edge: .left,
            parameters: .init(values: [.regionDepth: .number(0.3), .regionSpan: .number(0.8)]),
            presentation: nil, valueMapping: nil).applying(to: original)
        let globalEdit = GestureConfigurationCommand.patch(profileID: AppProfile.defaultID, edge: .top,
            parameters: .init(values: [.regionDepth: .number(0.3), .regionSpan: .number(0.8)]),
            presentation: nil, valueMapping: nil)
        XCTAssertThrowsError(try globalEdit.applying(to: custom))
        XCTAssertEqual(custom.defaultProfile, original.defaultProfile)
    }
    func testPartiallyAssignedWindowStagesRemainRunnable() throws {
        var configuration = SpiraConfiguration.demo
        let index = try XCTUnwrap(configuration.profiles[0].gestureBindings.firstIndex { $0.startRegion == .top })
        configuration.profiles[0].fixtureGesture(index) { binding in binding.configureCustomFixture {
            if case .staged(var stages) = $0.operation {
                stages[0].positiveActionID = ""
                $0.operation = .staged(stages)
            }
        } }
        configuration.fixtureConstructOwners()
        try ConfigurationValidator.validate(configuration)
        XCTAssertTrue(configuration.resolvedGestures(for: nil).contains { $0.binding.startRegion == .top })
    }
    func testVolumeTemplateResolvesOnEveryCenteredEdgeAndKeepsDial() throws {
        let definition = try XCTUnwrap(AppPackageResources.initialGestures.first { $0.reference.gestureID == "volume" })
        for edge in GestureStartRegion.edges {
            let original = SpiraConfiguration.demo
            let binding = try XCTUnwrap(original.defaultProfile.gestureBindings.first { $0.startRegion == edge })
            let edits = GestureSourceEdits(configuration: original, profileID: AppProfile.defaultID,
                gestures: original.defaultProfile.gestureBindings, definitions: AppPackageResources.initialGestures)
            let candidate = try XCTUnwrap(edits.applyGesture(definition.reference, to: binding))
            try ConfigurationValidator.validate(candidate)
            let resolved = try XCTUnwrap(candidate.resolvedGestures(for: nil).first { $0.binding.startRegion == edge })
            XCTAssertEqual(resolved.binding.triggerConfiguration, .init())
            XCTAssertEqual(EdgeActivationRegion(edge: edge, rect: resolved.binding.startRect).center, 0.5, accuracy: 0.000001)
            XCTAssertEqual(resolved.actions.first { $0.id == resolved.binding.continuousActionID }?.type, .volume)
            XCTAssertEqual(candidate.resolvedDial(for: nil).actions, original.resolvedDial(for: nil).actions)
            XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: JSONEncoder().encode(candidate)), candidate)
        }
    }
    func testCommonLocalPreferencesSurviveVolumeApplication() throws {
        let definition = try XCTUnwrap(AppPackageResources.initialGestures.first { $0.reference.gestureID == "volume" })
        var package = AppPackageResources.values
        package.manifest.version = "99.0.0"
        let recommended = try XCTUnwrap(GestureSourceAdapter.definitions(from: package, locale: "en").first { $0.reference.gestureID == definition.reference.gestureID })
        var original = try PackageSourceLifecycle.storing(package, in: .demo, acquisition: .appResource)
        original.profiles[0].fixtureGesture(0) { $0.armingSeconds = 0.2; $0.hapticEnabled = false }
        let binding = try XCTUnwrap(original.defaultProfile.gestureBindings.first { $0.startRegion == .top })
        let edits = GestureSourceEdits(configuration: original, profileID: AppProfile.defaultID,
            gestures: original.defaultProfile.gestureBindings, definitions: [recommended])
        let candidate = try XCTUnwrap(edits.applyGesture(recommended.reference, to: binding))
        try ConfigurationValidator.validate(candidate)
        XCTAssertEqual(candidate.resolvedGestures(for: nil).first { $0.binding.startRegion == .top }?.binding.armingSeconds, 0.2)
    }
    func testAuthoredGeometryRecommendationsAreRejectedAndCannotRun() throws {
        let configuration = SpiraConfiguration.demo
        var wire = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(configuration)) as? [String: Any])
        var profiles = try XCTUnwrap(wire["profiles"] as? [[String: Any]])
        var edges = try XCTUnwrap(profiles[0]["edges"] as? [String: [String: Any]])
        var settings = try XCTUnwrap(edges["top"]?["settings"] as? [String: Any])
        settings["suggestedTriggerDefaults"] = ["regionDepth": 0.1]
        edges["top"]?["settings"] = settings; profiles[0]["edges"] = edges; wire["profiles"] = profiles
        XCTAssertThrowsError(try ConfigurationRecovery.candidate(JSONSerialization.data(withJSONObject: wire)))
        XCTAssertFalse(configuration.resolvedDial(for: nil).actions.isEmpty)
    }
    func testUnmigratedEdgeCannotRunAndDoesNotDisableDial() throws {
        var configuration = SpiraConfiguration.demo
        let index = try XCTUnwrap(configuration.profiles[0].gestureBindings.firstIndex { $0.startRegion == .top })
        configuration.profiles[0].fixtureGesture(index) { $0.interaction = .continuous(.init(actionID: "window.leftHalf")); $0.editingPolicy = .unrestricted }
        XCTAssertFalse(configuration.resolvedGestures(for: nil).contains { $0.binding.startRegion == .top })
        XCTAssertFalse(configuration.resolvedDial(for: nil).actions.isEmpty)
        XCTAssertThrowsError(try ConfigurationValidator.validate(configuration))

        configuration = .demo
        let actionIndex = try XCTUnwrap(configuration.actions.firstIndex { $0.id == "window.leftHalf" })
        configuration.fixtureAction(actionIndex) { $0.configuration = .keyboardShortcut(.init(keyCode: 38, modifiers: [], display: "J")) }
        XCTAssertTrue(configuration.resolvedGestures(for: nil).contains { $0.binding.startRegion == .top })
        // The original locked window snapshot still rejects changing its stored action in place.
        XCTAssertThrowsError(try ConfigurationValidator.validate(configuration))
    }
    func testDemoConfigAndAppFallback() throws {
        let config = SpiraConfiguration.withSampleAppDials
        try ConfigurationValidator.validate(config)
        XCTAssertEqual(config.profile(for: "com.apple.Safari")?.id, "safari")
        XCTAssertEqual(config.profile(for: "com.apple.finder")?.id, "finder")
        XCTAssertEqual(config.profile(for: "com.example.other")?.id, AppProfile.defaultID)
        var disabled = config
        disabled.profiles[1].isEnabled = false
        XCTAssertEqual(disabled.profile(for: "com.apple.Safari")?.id, AppProfile.defaultID)
        XCTAssertEqual(config.resolvedGestures(for: "com.apple.Safari").count, 4)
    }

    func testLocalActionUpdatesOneInputAndSnapshotsRemainStable() throws {
        let source = SpiraConfiguration.demo
        let original = try XCTUnwrap(source.action("window.leftHalf"))
        var config = try source.settingAction(original, at: .init(profileID: "default", region: nil, slot: .dial(nil)))
        let id = try XCTUnwrap(config.defaultProfile.dial?.actionIDs.last)
        let dial = config.resolvedDial(for: nil)
        let track = config.resolvedGestures(for: nil).first { $0.binding.id == "top" }!
        var renamed = try XCTUnwrap(config.action(id)); renamed.name = "Local Rename"
        config = try config.settingAction(renamed, at: .init(profileID: "default", region: nil, slot: .dial(id)))
        XCTAssertEqual(dial.actions.last?.name, "Left Half")
        XCTAssertEqual(track.action("window.leftHalf")?.name, "Left Half")
        XCTAssertEqual(config.resolvedDial(for: nil).actions.last?.name, "Local Rename")
        XCTAssertEqual(config.resolvedGestures(for: nil)[0].action("window.leftHalf")?.name, "Left Half")
        try ConfigurationValidator.validate(config)
    }

    func testDialInheritanceExplicitEmptyAndDisabledProfileFallback() {
        var config = SpiraConfiguration.withSampleAppDials
        config.profiles[1].storeDial(nil)
        XCTAssertEqual(config.resolvedDial(for: "com.apple.Safari").actions, config.resolvedDial(for: nil).actions)
        config.profiles[1].storeDial(.init(actionIDs: []))
        XCTAssertTrue(config.resolvedDial(for: "com.apple.Safari").actions.isEmpty)
        config.profiles[1].isEnabled = false
        XCTAssertEqual(config.resolvedDial(for: "com.apple.Safari").actions, config.resolvedDial(for: nil).actions)
    }
    func testDialReorderingHandlesMultiplePositionsAndOnlyDetachesTheChosenProfile() throws {
        let applications = (0..<4).map { DialConfigurationMutation.Application(name: "App \($0)", bundleIdentifier: "fixture.app.\($0)") }
        var source = try DialConfigurationMutation.applications(applications).applying(to: .withSampleAppDials, profileID: AppProfile.defaultID)
        source.profiles[0].fixtureDial { $0.origin = .init(packageID: "org.example.fixture", packageVersion: "1.0.0", contentKind: .gesture, contentID: "fixture.preset") }
        source.profiles[1].storeDial(nil)
        source.profiles[1].setDialEnabled(false)
        source.fixtureConstructOwners()
        let original = source.dialConfiguration(for: source.profiles[1]).actionIDs
        for (positions, destination, order) in [([0, 2], 4, [1, 3, 0, 2]), ([1, 3], 0, [1, 3, 0, 2]), ([1, 2], 2, [0, 1, 2, 3])] {
            let next = try DialConfigurationMutation.move(IndexSet(positions), to: destination).applying(to: source, profileID: source.profiles[1].id)
            let changed = try XCTUnwrap(next.profiles[1].dial)
            XCTAssertEqual(changed.actionIDs.compactMap { next.action($0)?.configuration }, order.compactMap { source.action(original[$0])?.configuration })
            XCTAssertTrue(Set(changed.actionIDs).isDisjoint(with: original))
            XCTAssertEqual(changed.origin, source.defaultProfile.dial?.origin)
            XCTAssertFalse(next.profiles[1].isDialEnabled)
            XCTAssertEqual(next.defaultProfile, source.defaultProfile)
            XCTAssertEqual(next.profiles[1].edges, source.profiles[1].edges)
            XCTAssertNil(source.profiles[1].dial)
            XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: ConfigurationSnapshot.encode(next)), next)
        }
        XCTAssertThrowsError(try DialConfigurationMutation.move([4], to: 0).applying(to: source, profileID: source.profiles[1].id))
        XCTAssertThrowsError(try DialConfigurationMutation.move([0], to: 5).applying(to: source, profileID: source.profiles[1].id))
    }

    func testDialHapticsRemovalAndRestorePreserveOwnershipAndDisabledState() throws {
        var source = SpiraConfiguration.withSampleAppDials
        source.profiles[1].storeDial(nil)
        source.profiles[1].setDialEnabled(false)
        source.profiles[0].fixtureDial { $0.origin = .init(packageID: "org.example.fixture", packageVersion: "1.0.0", contentKind: .gesture, contentID: "fixture.preset") }
        source.fixtureConstructOwners()
        let target = source.profiles[1].id
        let changed = try DialConfigurationMutation.haptic(false).applying(to: source, profileID: target)
        let dial = try XCTUnwrap(changed.profiles[1].dial)
        XCTAssertFalse(dial.hapticEnabled)
        XCTAssertEqual(dial.origin?.contentID, "fixture.preset")
        XCTAssertEqual(changed.defaultProfile, source.defaultProfile)
        XCTAssertFalse(changed.profiles[1].isDialEnabled)
        var removed = changed
        for id in dial.actionIDs {
            removed = try DialConfigurationMutation.remove(id).applying(to: removed, profileID: target)
            XCTAssertNil(removed.action(id))
        }
        XCTAssertEqual(removed.profiles[1].dial?.actionIDs, [])
        XCTAssertFalse(removed.profiles[1].dial?.hapticEnabled ?? true)
        XCTAssertEqual(removed.profiles[1].dial?.origin, dial.origin)
        XCTAssertEqual(removed.defaultProfile, source.defaultProfile)
        let restored = try DialConfigurationMutation.restoreInheritance.applying(to: changed, profileID: target)
        XCTAssertEqual(restored, source)
        XCTAssertEqual(try DialConfigurationMutation.restoreInheritance.applying(to: source, profileID: AppProfile.defaultID), source)
        XCTAssertThrowsError(try DialConfigurationMutation.haptic(false).applying(to: source, profileID: "missing"))
    }

    func testSharedEdgeModesRetainValuesAndRestoreInheritance() throws {
        let original = SpiraConfiguration.withSampleAppDials
        let id = original.profiles[1].id
        let disabled = try GestureConfigurationCommand.disable(profileID: id, edge: .top).applying(to: original)
        XCTAssertEqual(disabled.defaultProfile, original.defaultProfile)
        XCTAssertEqual(disabled.profiles[1].gestureMode(for: .top), .disabled)
        XCTAssertNotNil(disabled.profiles[1].edges[.top]?.settings)
        XCTAssertEqual(try GestureConfigurationCommand.disable(profileID: id, edge: .top).applying(to: disabled), disabled)
        let enabled = try GestureConfigurationCommand.enable(profileID: id, edge: .top).applying(to: disabled)
        XCTAssertEqual(enabled.profiles[1].gestureMode(for: .top), .custom)
        XCTAssertTrue(enabled.effectiveGestures(for: enabled.profiles[1]).first { $0.startRegion == .top }!.isEnabled)
        let restored = try GestureConfigurationCommand.inherit(profileID: id, edge: .top).applying(to: enabled)
        XCTAssertEqual(restored, original)
        XCTAssertThrowsError(try GestureConfigurationCommand.inherit(profileID: AppProfile.defaultID, edge: .top).applying(to: original))
    }

    func testSharedPatchPreservesDisabledStateAndCapturedDimensions() throws {
        let original = SpiraConfiguration.withSampleAppDials
        let id = original.profiles[1].id
        let disabled = try GestureConfigurationCommand.disable(profileID: id, edge: .top).applying(to: original)
        let changed = try GestureConfigurationCommand.patch(profileID: id, edge: .top,
            parameters: .init(values: [.hapticEnabled: .boolean(false)]), presentation: nil, valueMapping: nil).applying(to: disabled)
        XCTAssertEqual(changed.profiles[1].gestureMode(for: .top), .disabled)
        XCTAssertFalse(changed.profiles[1].edges[.top]!.settings!.hapticEnabled)
        XCTAssertEqual(changed.profiles[1].edges[.top]?.settings?.triggerSize, original.defaultProfile.edges[.top]?.settings?.triggerSize)
        XCTAssertEqual(changed.defaultProfile, original.defaultProfile)
    }

    func testSameRouteReapplicationRetainsLocalParametersWithoutHistory() throws {
        let original = SpiraConfiguration.withSampleAppDials
        let id = original.profiles[1].id
        let reference = AppPackageResources.gestureReference(packageID: "app.spira.values", gestureID: "volume")
        let installed = try GestureConfigurationCommand.applyGesture(reference: reference, destination: .application("com.apple.Safari"), placement: .edge(.top)).applying(to: original, catalog: { try NativeContentCatalog.fixture(configuration: $0, locale: "en") })
        let tuned = try GestureConfigurationCommand.patch(profileID: id, edge: .top,
            parameters: .init(values: [.speed: .number(2), .hapticEnabled: .boolean(false)]), presentation: nil, valueMapping: nil).applying(to: installed)
        let disabled = try GestureConfigurationCommand.disable(profileID: id, edge: .top).applying(to: tuned)
        let reset = try GestureConfigurationCommand.applyGesture(reference: reference, destination: .application("com.apple.Safari"), placement: .edge(.top)).applying(to: disabled, catalog: { try NativeContentCatalog.fixture(configuration: $0, locale: "en") })
        let b = reset.effectiveGestures(for: reset.profiles[1]).first { $0.startRegion == .top }!
        XCTAssertFalse(b.isEnabled)
        XCTAssertFalse(b.hapticEnabled)
        XCTAssertEqual(b.continuousTuning?.relativeSpeed, 2)
        XCTAssertEqual(b.origin?.contentID, "volume")
    }

    func testSharedEditingDimensionsAndDisabledProfileProjection() throws {
        let original = SpiraConfiguration.withSampleAppDials, id = original.profiles[1].id
        let sized = try GestureConfigurationCommand.patch(profileID: AppProfile.defaultID, edge: .top,
            parameters: .init(values: [.regionDepth: .number(0.09), .regionSpan: .number(0.35)]), presentation: nil, valueMapping: nil).applying(to: original)
        var draft = try XCTUnwrap(sized.effectiveGestures(for: sized.profiles[1]).first { $0.startRegion == .top })
        draft.triggerSize = .init(depth: 0.06, length: 0.25)
        let commands = try GestureConfigurationCommand.editing(draft, profileID: id, in: sized)
        let custom = try GestureConfigurationCommand.applying(commands, to: sized)
        XCTAssertEqual(custom.profiles[1].edges[.top]?.settings?.triggerSize, draft.triggerSize)
        let inactive = try GestureConfigurationCommand.profileEnabled(id: id, enabled: false).applying(to: custom)
        let description = try GestureConfigurationDescription.make(profileID: id, edge: .top, configuration: inactive)
        XCTAssertEqual(description.source, .app)
        XCTAssertTrue(description.configuredEnabled)
        XCTAssertFalse(description.effectiveEnabled)
        XCTAssertEqual(description.suppressionReason, "profile_inactive")
        XCTAssertEqual(description.routed.source, "global")
        XCTAssertTrue(description.routed.enabled)
        XCTAssertEqual(inactive.defaultProfile, sized.defaultProfile)
        draft.origin = nil
        XCTAssertThrowsError(try GestureConfigurationCommand.editing(draft, profileID: id, in: sized))
    }

    func testAppIdentityMatchingIsExactAndAmbiguityDoesNotPickFirst() {
        let identities: [InstalledApplicationIdentity] = [.init(name: "Editor", bundleIdentifier: "com.example.b"),
            .init(name: "Editor", bundleIdentifier: "com.example.a")]
        XCTAssertEqual(GestureApplicationTarget.matches("editor", installed: identities, configuration: .withSampleAppDials).map(\.bundleIdentifier), ["com.example.a", "com.example.b"])
        XCTAssertEqual(GestureApplicationTarget.matches("com.example.b", installed: identities, configuration: .withSampleAppDials).map(\.bundleIdentifier), ["com.example.b"])
        XCTAssertTrue(GestureApplicationTarget.matches("Edit", installed: identities, configuration: .withSampleAppDials).isEmpty)
        XCTAssertTrue(GestureApplicationTarget.matches("COM.EXAMPLE.B", installed: identities, configuration: .withSampleAppDials).isEmpty)
        XCTAssertEqual(GestureApplicationTarget.matches("com.apple.Safari", installed: [], configuration: .withSampleAppDials).count, 1)
    }

}

extension ProfileResolutionTests {
    func testAbsentAppInspectionHasNoSyntheticOwnerAndDoesNotAllocate() throws {
        let source = SpiraConfiguration.demo
        let before = try ConfigurationSnapshot.encode(source)
        let view = try ConfigurationResolver.resolve(source, mode: .inspect(target: .application("fixture.absent")))
        XCTAssertNil(view.storedProfile)
        XCTAssertNil(view.storedAppProfileID)
        XCTAssertEqual(view.requestedBundleIdentifier, "fixture.absent")
        XCTAssertEqual(view.routing, .notEvaluated)
        XCTAssertNil(view.executable)
        XCTAssertTrue(view.edges.allSatisfy { $0.ownership == .global && $0.mode == .inherit })
        XCTAssertEqual(view.edges.map(\.binding), source.effectiveGestures(for: source.defaultProfile))
        let description = try GestureConfigurationDescription.make(target: .application("fixture.absent"), edge: .top, configuration: source)
        XCTAssertNil(description.target.profileID)
        XCTAssertEqual(description.target.bundleIdentifier, "fixture.absent")
        XCTAssertEqual(description.routed.evaluation, "evaluated")
        XCTAssertEqual(description.routed.profileID, AppProfile.defaultID)
        XCTAssertEqual(try ConfigurationSnapshot.encode(source), before)
        XCTAssertThrowsError(try ConfigurationResolver.resolve(source, mode: .inspect(target: .profile("missing"))))
    }
    func testInspectionAndDiagnosticWithoutForegroundDoNotClaimRouting() throws {
        let source = SpiraConfiguration.demo
        for mode: ConfigurationResolutionMode in [.inspect(target: .global), .diagnostic(target: .global, foreground: nil)] {
            let view = try ConfigurationResolver.resolve(source, mode: mode)
            XCTAssertEqual(view.routing, .notEvaluated)
            XCTAssertNil(view.executable)
            XCTAssertEqual(view.edges.count, 4)
        }
        let description = try GestureConfigurationDescription.make(profileID: AppProfile.defaultID, edge: .top, configuration: source)
        XCTAssertEqual(description.routed.evaluation, "notEvaluated")
        XCTAssertNil(description.routed.profileID)
        XCTAssertTrue(try XCTUnwrap(ConfigurationResolver.resolve(source, mode: .execute(foreground: nil)).executable).context.profileID == AppProfile.defaultID)
    }
    func testInactiveAppInspectionRetainsItsContentWhileExecutionFallsBack() throws {
        let source = SpiraConfiguration.withSampleAppDials
        var local = try GestureConfigurationCommand.disable(profileID: "safari", edge: .top).applying(to: source)
        local.profiles[1].isEnabled = false
        let view = try ConfigurationResolver.resolve(local, mode: .diagnostic(target: .profile("safari"), foreground: "com.apple.Safari"))
        XCTAssertFalse(view.profileActive)
        XCTAssertNil(view.executable)
        XCTAssertEqual(view.edges.first { $0.binding.startRegion == .top }?.ownership, .app)
        XCTAssertFalse(try XCTUnwrap(view.edges.first { $0.binding.startRegion == .top }).configuredEnabled)
        XCTAssertEqual(view.routing, .evaluated(profileID: AppProfile.defaultID, enabled: true, reason: nil))
        XCTAssertTrue(local.resolvedGestures(for: "com.apple.Safari").contains { $0.binding.startRegion == .top })
        local.profiles[0].isEnabled = false
        XCTAssertNil(try ConfigurationResolver.resolve(local, mode: .execute(foreground: "com.apple.Safari")).executable)
        XCTAssertEqual(try ConfigurationResolver.resolve(local, mode: .inspect(target: .profile("safari"))).edges.count, 4)
    }
    func testResolveAvailabilityAndExecutionRoutingRemainSeparateAndCaptured() throws {
        var source = SpiraConfiguration.demo
        source.profiles.append(.init(id: "resolve", bundleIdentifier: "com.blackmagic-design.DaVinciResolve", isEnabled: true))
        source.sourceEntries.append(.init(package: AppPackageResources.resolve, acquisition: .appResource))
        let definitions = AppPackageResources.initialGestures + (try! GestureSourceAdapter.definitions(from: AppPackageResources.resolve, locale: "en"))
        let definition = try XCTUnwrap(definitions.first { $0.reference.gestureID == "shuttle" })
        let configured = try GestureConfigurationCommand.applyGesture(reference: definition.reference, destination: .application("com.blackmagic-design.DaVinciResolve"), placement: .edge(.top))
            .applying(to: source, catalog: { try NativeContentCatalog.fixture(configuration: $0, locale: "en", gestures: definitions) })
        let inspected = try ConfigurationResolver.resolve(configured, mode: .inspect(target: .profile("resolve")))
        XCTAssertNil(inspected.edges.first { $0.binding.startRegion == .top }?.unavailableReason)
        XCTAssertFalse(configured.resolvedGestures(for: "com.apple.TextEdit").contains { $0.binding.origin?.packageID == "app.spira.resolve" })
        let captured = try XCTUnwrap(configured.resolvedProfile(for: "com.blackmagic-design.DaVinciResolve"))
        let top = try XCTUnwrap(captured.gestures.first { $0.binding.startRegion == .top })
        let changed = try GestureConfigurationCommand.disable(profileID: "resolve", edge: .top).applying(to: configured)
        XCTAssertFalse(changed.resolvedGestures(for: "com.blackmagic-design.DaVinciResolve").contains { $0.binding.startRegion == .top })
        XCTAssertTrue(top.binding.isEnabled)
        XCTAssertTrue(captured.gestures.contains { $0.binding.startRegion == .top })
    }
    func testUnavailableLocalActionIsInspectableButCannotExecute() throws {
        var source = SpiraConfiguration.demo
        let id = source.defaultProfile.gestureBindings[0].localActions[0].id
        let index = try XCTUnwrap(source.actions.firstIndex { $0.id == id })
        source.fixtureAction(index) { $0.isEnabled = false }
        let view = try ConfigurationResolver.resolve(source, mode: .inspect(target: .global))
        let top = try XCTUnwrap(view.edges.first { $0.binding.startRegion == .top })
        XCTAssertEqual(top.unavailableReason, "action_unavailable")
        XCTAssertNil(top.preview)
        XCTAssertFalse(source.resolvedGestures(for: nil).contains { $0.binding.startRegion == .top })
    }
}


extension ProfileResolutionTests {
    func testSharedExplanationSeparatesAppOwnershipRecipePolicyAndInheritance() throws {
        let original = SpiraConfiguration.withSampleAppDials
        let recipe = try XCTUnwrap(AppPackageResources.initialGestures.first { $0.reference.gestureID == "volume" })
        let catalog: (SpiraConfiguration) throws -> NativeContentCatalog = { try .fixture(configuration: $0, locale: "en") }
        let owned = try GestureConfigurationCommand.applyGesture(reference: recipe.reference, destination: .application("com.apple.Safari"), placement: .edge(.top)).applying(to: original, catalog: catalog)
        let locked = try GestureConfigurationDescription.make(profileID: "safari", edge: .top, configuration: owned)
        XCTAssertEqual(locked.source, .app)
        XCTAssertEqual(locked.sourceProfileID, "safari")
        XCTAssertEqual(locked.editingKind, .templateLocked)
        XCTAssertEqual(locked.contentOrigin, recipe.reference.origin)
        XCTAssertEqual(locked.inheritanceOrigin?.packageID, "app.spira.windows")
        let custom = try GestureConfigurationCommand.customize(profileID: "safari", edge: .top).applying(to: owned, catalog: catalog)
        let editable = try GestureConfigurationDescription.make(profileID: "safari", edge: .top, configuration: custom)
        XCTAssertEqual(editable.source, .app)
        XCTAssertEqual(editable.editingKind, .editableCopy)
        XCTAssertEqual(editable.contentOrigin, locked.contentOrigin)
        XCTAssertEqual(editable.inheritanceOrigin, locked.inheritanceOrigin)
        XCTAssertEqual(custom.defaultProfile, original.defaultProfile)
    }
}

extension ProfileResolutionTests {
    private func tuningCatalog(_ configuration: SpiraConfiguration) throws -> NativeContentCatalog {
        try .fixture(configuration: configuration, locale: "en")
    }
    private func tuningSource(_ package: String, _ gesture: String, in configuration: SpiraConfiguration) throws -> GestureSourceReference {
        try XCTUnwrap(tuningCatalog(configuration).gestures.first { $0.reference.source.packageID == package && $0.reference.gestureID == gesture }?.reference)
    }
    func testReplacementRetainsExactRouteTuningAndResetsCrossRouteWithoutHistory() throws {
        let initial = try GestureConfigurationCommand.storeOffer("app.spira.resolve").applying(to: .demo, catalog: tuningCatalog)
        let routes = try [("app.spira.windows", "split"), ("app.spira.values", "volume"), ("app.spira.resolve", "shuttle")].map { try tuningSource($0.0, $0.1, in: initial) }
        let destination = ConfigurationDestination.application("com.blackmagic-design.DaVinciResolve")
        for (oldIndex, old) in routes.enumerated() {
            var previous = try GestureConfigurationCommand.applyGesture(reference: old, destination: destination, placement: .edge(.top)).applying(to: initial, catalog: tuningCatalog)
            let index = try XCTUnwrap(previous.profiles.firstIndex { destination.matches($0) })
            var binding = try XCTUnwrap(previous.profiles[index].edges[.top]?.settings)
            binding.armingSeconds = 0.27; binding.hapticEnabled = false; binding.freezePointer = false
            binding.triggerSize = .init(depth: 0.12, length: 0.25)
            if binding.tuning != nil { binding.tuning = .init(fullRangeDistance: 0.8, neutralDistance: 0.19) }
            previous.profiles[index].storeGesture(binding)
            previous.profiles[index].edges[.top] = .disabled(binding)
            previous.profiles[index].isEnabled = false
            for (newIndex, incoming) in routes.enumerated() {
                let next = try GestureConfigurationCommand.applyGesture(reference: incoming, destination: destination, placement: .edge(.top)).applying(to: previous, catalog: tuningCatalog)
                let after = try XCTUnwrap(next.profiles[index].edges[.top]?.settings)
                XCTAssertEqual(after.tuning, oldIndex == newIndex ? binding.tuning : ContinuousControlTuning.defaults(for: after.interaction))
                XCTAssertEqual(after.armingSeconds, binding.armingSeconds)
                XCTAssertEqual(after.hapticEnabled, binding.hapticEnabled)
                XCTAssertEqual(after.freezePointer, binding.freezePointer)
                XCTAssertEqual(after.triggerSize, binding.triggerSize)
                XCTAssertTrue(next.profiles[index].edges[.top]!.isDisabled)
                XCTAssertFalse(next.profiles[index].isEnabled)
                XCTAssertEqual(next.defaultProfile, previous.defaultProfile)
                XCTAssertEqual(next.profiles[index].edges[.left], previous.profiles[index].edges[.left])
                XCTAssertTrue(Set(after.localActions.map(\.id)).isDisjoint(with: binding.localActions.map(\.id)))
                if oldIndex != newIndex {
                    let back = try GestureConfigurationCommand.applyGesture(reference: old, destination: destination, placement: .edge(.top)).applying(to: next, catalog: tuningCatalog)
                    let restored = try XCTUnwrap(back.profiles[index].edges[.top]?.settings)
                    XCTAssertEqual(restored.tuning, ContinuousControlTuning.defaults(for: restored.interaction))
                }
            }
        }
    }
    func testConfirmedAppCapturesGlobalInputOnceAndReturnToGlobalDropsWholeOwner() throws {
        var previous = SpiraConfiguration.demo
        let volume = try tuningSource("app.spira.values", "volume", in: previous)
        previous = try GestureConfigurationCommand.applyGesture(reference: volume, destination: .global, placement: .edge(.top)).applying(to: previous, catalog: tuningCatalog)
        var global = try XCTUnwrap(previous.defaultProfile.edges[.top]?.settings)
        global.tuning = .init(fullRangeDistance: 0.8, neutralDistance: 0.17)
        global.armingSeconds = 0.25; global.hapticEnabled = false
        global.triggerSize = .init(depth: 0.12, length: 0.25)
        previous.profiles[0].storeGesture(global)
        let destination = ConfigurationDestination.application("fixture.new.tuning")
        let prepared = try ConfigurationPlanner.prepare([.applyGesture(reference: volume, destination: destination, placement: .edge(.top))], in: previous, catalog: tuningCatalog)
        XCTAssertFalse(previous.profiles.contains { destination.matches($0) })
        var local = prepared.candidate
        let index = try XCTUnwrap(local.profiles.firstIndex { destination.matches($0) })
        let captured = try XCTUnwrap(local.profiles[index].edges[.top]?.settings)
        XCTAssertEqual(captured.tuning, global.tuning)
        XCTAssertEqual(captured.armingSeconds, global.armingSeconds)
        XCTAssertFalse(captured.hapticEnabled)
        XCTAssertEqual(captured.triggerSize, global.triggerSize)
        XCTAssertNil(local.profiles[index].edges[.left])
        local = try GestureConfigurationCommand.patch(profileID: AppProfile.defaultID, edge: .top, parameters: .init(values: [.speed: .number(2)]), presentation: nil, valueMapping: nil).applying(to: local)
        XCTAssertEqual(local.profiles[index].edges[.top]?.settings, captured)
        local = try GestureConfigurationCommand.disable(profileID: local.profiles[index].id, edge: .top).applying(to: local)
        let inherited = try GestureConfigurationCommand.inherit(profileID: local.profiles[index].id, edge: .top).applying(to: local)
        XCTAssertNil(inherited.profiles[index].edges[.top])
        let resolved = try ConfigurationResolver.resolve(inherited, mode: .inspect(target: destination.inspectionTarget))
        XCTAssertEqual(resolved.edges.first { $0.binding.startRegion == .top }?.binding.tuning, inherited.defaultProfile.edges[.top]?.settings?.tuning)
        XCTAssertTrue(resolved.edges.first { $0.binding.startRegion == .top }!.configuredEnabled)
    }
    func testHostDefaultsDiscoveryAndSelectiveContinuousResetShareNativePair() throws {
        var initial = try GestureConfigurationCommand.storeOffer("app.spira.resolve").applying(to: .demo, catalog: tuningCatalog)
        let destination = ConfigurationDestination.application("com.blackmagic-design.DaVinciResolve")
        for (package, gesture, speed) in [("app.spira.values", "volume", 1.0), ("app.spira.resolve", "shuttle", 2.2)] {
            let reference = try tuningSource(package, gesture, in: initial)
            initial = try GestureConfigurationCommand.applyGesture(reference: reference, destination: destination, placement: .edge(.top)).applying(to: initial, catalog: tuningCatalog)
            let index = try XCTUnwrap(initial.profiles.firstIndex { destination.matches($0) })
            var before = try XCTUnwrap(initial.profiles[index].edges[.top]?.settings)
            before.tuning = .init(fullRangeDistance: 0.8, neutralDistance: 0.18)
            before.armingSeconds = 0.22; before.hapticEnabled = false; before.freezePointer = false
            initial.profiles[index].storeGesture(before)
            let description = try GestureConfigurationService.describe(.init(profileID: initial.profiles[index].id, edge: "top"), in: initial)
            XCTAssertEqual(description.definitions.first { $0.id == .speed }?.defaultValue?.number, speed)
            XCTAssertEqual(description.preferences?.definitions.first { $0.id == "speed" }?.parameter?.defaultValue?.number, speed)
            XCTAssertEqual(description.preferences?.definitions.first { $0.id == "speed" }?.storage, .bindingField)
            let reset = try GestureConfigurationService.applying(.init(profileID: initial.profiles[index].id, edge: "top", parameters: .init(values: [.speed: .number(speed), .neutralDistance: .number(0.1)])), to: initial)
            var expected = before; expected.tuning = ContinuousControlTuning.defaults(for: before.interaction)
            XCTAssertEqual(reset.profiles[index].edges[.top]?.settings, expected)
            let backup = try ConfigurationSnapshot.encodeForStorage(reset)
            let restored = try ConfigurationRecovery.candidate(backup)
            XCTAssertEqual(restored.profiles.first { $0.id == reset.profiles[index].id }?.edges[.top]?.settings?.tuning, expected.tuning)
        }
    }
}

extension ProfileResolutionTests {
    func testDisabledWithoutSettingsCapturesGlobalInputAndDialHapticsButKeepsDisabledMarkers() throws {
        var previous = SpiraConfiguration.demo
        var global = try XCTUnwrap(previous.defaultProfile.edges[.top]?.settings)
        global.armingSeconds = 0.31; global.hapticEnabled = false; global.freezePointer = false
        previous.profiles[0].edges[.top] = .disabled(global)
        var dial = try XCTUnwrap(previous.defaultProfile.dial); dial.hapticEnabled = false
        previous.profiles[0].storeDial(dial)
        let destination = ConfigurationDestination.application("fixture.disabled.input")
        previous.profiles.append(.init(id: "disabled-input", bundleIdentifier: destination.bundleIdentifier,
            edges: [.top: .disabled(nil)], dialOverride: .disabled(nil), isEnabled: false))
        let edgeReference = try tuningSource("app.spira.windows", "split", in: previous)
        let dialReference = try tuningSource("app.spira.starter", "starter.basic", in: previous)
        let candidate = try ConfigurationPlanner.prepare([
            .applyGesture(reference: edgeReference, destination: destination, placement: .edge(.top)),
            .applyGesture(reference: dialReference, destination: destination, placement: .dial)
        ], in: previous, catalog: tuningCatalog).candidate
        let app = try XCTUnwrap(candidate.profiles.last)
        XCTAssertFalse(app.isEnabled)
        XCTAssertTrue(app.edges[.top]!.isDisabled)
        XCTAssertEqual(app.edges[.top]?.settings?.armingSeconds, global.armingSeconds)
        XCTAssertFalse(app.edges[.top]!.settings!.hapticEnabled)
        XCTAssertFalse(app.edges[.top]!.settings!.freezePointer)
        XCTAssertEqual(app.edges[.top]?.settings?.triggerSize, global.triggerSize)
        XCTAssertTrue(app.dialOverride.isDisabled)
        XCTAssertFalse(app.dialOverride.settings!.hapticEnabled)
        XCTAssertEqual(candidate.defaultProfile, previous.defaultProfile)
    }
    func testManualModeSwitchKeepsCommonInputAndDropsPreviousCalibration() throws {
        var configuration = SpiraConfiguration.demo
        var before = try XCTUnwrap(configuration.defaultProfile.edges[.top]?.settings)
        before.editingPolicy = .unrestricted; before.armingSeconds = 0.29
        before.hapticEnabled = false; before.freezePointer = false
        before.triggerSize = .init(depth: 0.12, length: 0.25)
        configuration.profiles[0].storeGesture(before)
        let volume = try XCTUnwrap(GestureOperation.continuous.preparing(before))
        let candidate = try GestureConfigurationCommand.applying(GestureConfigurationCommand.editing(volume, profileID: AppProfile.defaultID, in: configuration), to: configuration)
        let stored = try XCTUnwrap(candidate.defaultProfile.edges[.top]?.settings)
        XCTAssertEqual(stored.tuning, ContinuousControlTuning.defaults(for: stored.interaction))
        XCTAssertEqual(stored.armingSeconds, before.armingSeconds)
        XCTAssertEqual(stored.hapticEnabled, before.hapticEnabled)
        XCTAssertEqual(stored.freezePointer, before.freezePointer)
        XCTAssertEqual(stored.triggerSize, before.triggerSize)
        var tuned = stored; tuned.tuning = .init(fullRangeDistance: 0.8, neutralDistance: 0.2)
        let staged = try XCTUnwrap(GestureOperation.stages.preparing(tuned))
        XCTAssertNil(staged.tuning)
        let again = try XCTUnwrap(GestureOperation.continuous.preparing(staged))
        XCTAssertEqual(again.tuning, .init())
    }
}
