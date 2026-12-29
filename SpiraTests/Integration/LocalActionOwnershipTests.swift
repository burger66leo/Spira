import XCTest

final class LocalActionOwnershipTests: XCTestCase {
    private func website(_ url: String = "https://example.com") -> SpiraAction {
        .init(name: "Website", icon: "link", configuration: .openURL(url))
    }
    func testWireStoresActionsOnlyInsideTheirInteractionAndRoundTrips() throws {
        let source = SpiraConfiguration.demo
        let data = try JSONEncoder().encode(source)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(object["actions"])
        let profiles = try XCTUnwrap(object["profiles"] as? [[String: Any]])
        let dial = try XCTUnwrap((profiles[0]["dial"] as? [String: Any])?["settings"] as? [String: Any])
        XCTAssertEqual((dial["localActions"] as? [Any])?.count, source.defaultProfile.dial?.actionIDs.count)
        let gestures = try XCTUnwrap((profiles[0]["edges"] as? [String: [String: Any]])?.values.compactMap { $0["settings"] as? [String: Any] })
        XCTAssertTrue(gestures.allSatisfy { $0["localActions"] != nil })
        XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: data), source)
        XCTAssertFalse(source.actions.contains { $0.id == "default.chatgpt" })
    }
    func testEqualDialItemsAreIndependentAndKeepIdentityWhenEdited() throws {
        var configuration = SpiraConfiguration.demo
        configuration.profiles[0].storeDial(.init(actionIDs: []))

        let append = ActionPlacement(profileID: "default", region: nil, slot: .dial(nil))
        configuration = try configuration.settingAction(website(), at: append)
        configuration = try configuration.settingAction(website(), at: append)
        let ids = try XCTUnwrap(configuration.defaultProfile.dial?.actionIDs)
        let first = ids[ids.count - 2], second = ids.last!
        XCTAssertNotEqual(first, second)
        let target = ActionPlacement(profileID: "default", region: nil, slot: .dial(first))
        configuration = try configuration.settingAction(website("https://example.org"), at: target)
        XCTAssertEqual(configuration.defaultProfile.dial?.actionIDs, ids)
        XCTAssertEqual(configuration.action(second)?.configuration, .openURL("https://example.com"))
        XCTAssertEqual(configuration.action(first)?.configuration, .openURL("https://example.org"))
        configuration = try configuration.settingAction(nil, at: target)
        XCTAssertNil(configuration.action(first))
        XCTAssertNotNil(configuration.action(second))
        XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: JSONEncoder().encode(configuration)), configuration)
    }
    func testEditingInheritedDialCopiesAllItemsAndKeepsGlobalUnchanged() throws {
        var configuration = SpiraConfiguration.withSampleAppDials
        configuration.profiles[1].storeDial(nil);
        let global = configuration.defaultProfile
        let ids = try XCTUnwrap(global.dial?.actionIDs)
        let target = ActionPlacement(profileID: "safari", region: nil, slot: .dial(ids[0]))
        let result = try configuration.settingAction(website(), at: target)
        XCTAssertEqual(result.defaultProfile, global)
        let custom = try XCTUnwrap(result.profiles[1].dial)
        XCTAssertEqual(custom.actionIDs.count, ids.count)
        XCTAssertTrue(Set(custom.actionIDs).isDisjoint(with: ids))
        XCTAssertEqual(result.action(ids[0]), configuration.action(ids[0]))
        XCTAssertEqual(result.action(custom.actionIDs[0])?.configuration, website().configuration)
    }
    func testSharedOrUnownedSettingsCannotBeEncodedOrCommitted() throws {
        var configuration = SpiraConfiguration.withSampleAppDials
        configuration.profiles[1].storeDial(configuration.defaultProfile.dial)
        XCTAssertThrowsError(try ConfigurationValidator.validate(configuration))
        XCTAssertThrowsError(try JSONEncoder().encode(configuration))
        configuration = .withSampleAppDials; configuration.profiles[0].fixtureDial { $0.localActions.append(website()) }
        XCTAssertThrowsError(try ConfigurationValidator.validate(configuration))
        XCTAssertThrowsError(try JSONEncoder().encode(configuration))
    }
    func testInvalidCapabilityMissingTargetAndUnconfiguredDraftAreRejected() throws {
        let configuration = SpiraConfiguration.demo
        let target = ActionPlacement(profileID: "default", region: nil, slot: .dial(nil))
        XCTAssertThrowsError(try configuration.settingAction(.init(name: "Volume", icon: "speaker", configuration: .volume), at: target))
        XCTAssertThrowsError(try configuration.settingAction(website(""), at: target))
        XCTAssertThrowsError(try configuration.settingAction(website(), at: .init(profileID: "missing", region: nil, slot: .dial(nil))))
        XCTAssertThrowsError(try configuration.settingAction(website(), at: .init(profileID: "default", region: nil, slot: .dial("missing"))))
    }
    func testChangingOneCustomStageDoesNotChangeOtherPositionsOrSourceTemplate() throws {
        let source = SpiraConfiguration.demo
        let edits = GestureSourceEdits(configuration: source, profileID: "default", gestures: source.defaultProfile.gestureBindings,
            definitions: AppPackageResources.initialGestures)
        let binding = source.defaultProfile.gestureBindings[0]
        let custom = try XCTUnwrap(edits.convertToCustom(binding))
        let original = custom.defaultProfile.gestureBindings[0]
        let placement = ActionPlacement(profileID: "default", region: .top, slot: .stage(0, negative: true))
        let changed = try custom.settingAction(.init(name: "Restore", icon: "macwindow", configuration: .windowCommand(.restore)), at: placement)
        XCTAssertEqual(changed.defaultProfile.gestureBindings[0].positiveActionIDs, original.positiveActionIDs)
        XCTAssertNotEqual(changed.defaultProfile.gestureBindings[0].negativeActionIDs[0], original.negativeActionIDs[0])
        XCTAssertEqual(source.defaultProfile.gestureBindings[0], binding)
        try ConfigurationValidator.validate(changed)
    }
    func testOrdinaryRepeatedPositionsReceiveSeparateStoredSettings() throws {
        var configuration = SpiraConfiguration.demo
        let id = configuration.defaultProfile.gestureBindings[0].negativeActionIDs[0]
        configuration.profiles[0].fixtureGesture(0) { $0.interaction = .staged([
            .init(negativeActionID: id, positiveActionID: id)]); $0.editingPolicy = .unrestricted }
        configuration.fixtureConstructOwners()
        let binding = configuration.defaultProfile.gestureBindings[0]
        let negative = binding.negativeActionIDs[0], positive = binding.positiveActionIDs[0]
        XCTAssertNotEqual(negative, positive)
        XCTAssertEqual(configuration.action(negative)?.configuration, configuration.action(positive)?.configuration)
        let changed = try configuration.settingAction(.init(name: "Restore", icon: "macwindow", configuration: .windowCommand(.restore)), at: .init(profileID: "default", region: .top, slot: .stage(0, negative: true)))
        XCTAssertEqual(changed.action(positive), configuration.action(positive))
        try ConfigurationValidator.validate(changed)
    }
}

extension XCTestCase {
    /// Copies preserve behavior and configured values while receiving new local identities.
    func assertIndependentInteractionCopy(_ source: GestureBinding, _ target: GestureBinding,
        sourceActions: [SpiraAction], targetActions: [SpiraAction], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(source.referencedActionIDs.count, target.referencedActionIDs.count, file: file, line: line)
        let mapping = Dictionary(zip(source.referencedActionIDs, target.referencedActionIDs), uniquingKeysWith: { first, _ in first })
        XCTAssertEqual(target.interaction, source.interaction.remappingActions(mapping), file: file, line: line)
        XCTAssertEqual(target.triggerConfiguration, source.triggerConfiguration.remappingActions(mapping), file: file, line: line)
        XCTAssertTrue(Set(source.referencedActionIDs).isDisjoint(with: target.referencedActionIDs), file: file, line: line)
        for (old, new) in mapping where !old.isEmpty {
            guard var original = sourceActions.first(where: { $0.id == old }), let copy = targetActions.first(where: { $0.id == new }) else {
                XCTFail("Copy lost configured Action", file: file, line: line); continue
            }
            original.id = new; original.templateSlot?.id = new
            XCTAssertEqual(copy, original, file: file, line: line)
        }
    }
}

extension LocalActionOwnershipTests {
    func testInheritedEdgePreparationAllocatesOnceAndLaterEditsKeepOwnership() throws {
        let source = SpiraConfiguration.withSampleAppDials
        var allocated = 0
        let prepared = try ConfigurationPlanner.prepare([.disable(profileID: "safari", edge: .top)], in: source,
            allocateID: { allocated += 1; return "owned.\(allocated)" })
        let first = try XCTUnwrap(prepared.candidate.profiles[1].edges[.top]?.settings)
        XCTAssertEqual(allocated, source.defaultProfile.edges[.top]?.settings?.localActions.count)
        XCTAssertEqual(prepared.candidate.defaultProfile, source.defaultProfile)
        XCTAssertEqual(prepared.candidate.profiles[2], source.profiles[2])
        XCTAssertEqual(first.origin, source.defaultProfile.edges[.top]?.settings?.origin)
        XCTAssertTrue(first.hasAuthoringConstraints)
        XCTAssertTrue(Set(first.localActions.map(\.id)).isDisjoint(with: source.actions.map(\.id)))
        XCTAssertEqual(first.origin, source.defaultProfile.edges[.top]?.settings?.origin)
        let enabled = try ConfigurationPlanner.prepare([.enable(profileID: "safari", edge: .top)], in: prepared.candidate,
            allocateID: { XCTFail("Owned toggle must not allocate"); return "unexpected" })
        XCTAssertEqual(enabled.candidate.profiles[1].edges[.top]?.settings, first)
        let encoded = try JSONEncoder().encode(prepared.candidate)
        let decoded = try JSONDecoder().decode(SpiraConfiguration.self, from: encoded)
        XCTAssertEqual(decoded, prepared.candidate)
        XCTAssertEqual(allocated, first.localActions.count)
        let removed = try GestureConfigurationCommand.inherit(profileID: "safari", edge: .top).applying(to: enabled.candidate)
        XCTAssertEqual(removed, source)
    }
    func testCopyRejectsAllocatorCollisionsAndDoesNotMutateSource() throws {
        let source = SpiraConfiguration.withSampleAppDials
        let binding = source.defaultProfile.gestureBindings[0]
        XCTAssertThrowsError(try InteractionOwnership.copy(binding, allocateID: { "duplicate" }))
        XCTAssertThrowsError(try InteractionOwnership.copy(binding, allocateID: { binding.localActions[0].id }))
        XCTAssertThrowsError(try ConfigurationPlanner.prepare([.disable(profileID: "safari", edge: .top)], in: source,
            allocateID: { source.actions[0].id }))
        XCTAssertEqual(source, .withSampleAppDials)
    }
    func testLocalRecordOrderDoesNotChangeRevisionOrDialSelectionOrder() throws {
        let source = SpiraConfiguration.demo
        var reordered = source
        reordered.profiles[0].fixtureDial { $0.localActions.reverse() }
        XCTAssertEqual(source, reordered)
        XCTAssertEqual(try ConfigurationSnapshot.revision(for: ConfigurationSnapshot.encode(source)), try ConfigurationSnapshot.revision(for: ConfigurationSnapshot.encode(reordered)))
        reordered.profiles[0].fixtureDial { $0.actionIDs.reverse() }
        XCTAssertNotEqual(source, reordered)
        XCTAssertNotEqual(try ConfigurationSnapshot.revision(for: ConfigurationSnapshot.encode(source)), try ConfigurationSnapshot.revision(for: ConfigurationSnapshot.encode(reordered)))
    }
    func testDialModeOnlyToggleAndEdgeEmptyDisabledMaterializationAreDistinct() throws {
        var source = SpiraConfiguration.withSampleAppDials
        source.profiles[1].storeDial(nil)
        source.profiles[1].edges[.top] = .disabled(nil)
        let dialOff = try GestureConfigurationCommand.dialEnabled(profileID: "safari", enabled: false).applying(to: source)
        XCTAssertNil(dialOff.profiles[1].dial)
        XCTAssertTrue(dialOff.profiles[1].dialOverride.isDisabled)
        let dialOn = try GestureConfigurationCommand.dialEnabled(profileID: "safari", enabled: true).applying(to: dialOff)
        XCTAssertEqual(dialOn, source)
        let edgeOn = try GestureConfigurationCommand.enable(profileID: "safari", edge: .top).applying(to: source)
        XCTAssertNotNil(edgeOn.profiles[1].edges[.top]?.settings)
        XCTAssertEqual(edgeOn.defaultProfile, source.defaultProfile)
    }
}

extension LocalActionOwnershipTests {
    func testRemovingFirstDialItemPreservesTheNextItemsPackageAttribution() throws {
        let source = try OwnedInteractionFixture.windowDial(operations: ["window.leftHalf", "window.rightHalf"])
        let ids = try XCTUnwrap(source.defaultProfile.dial?.actionIDs)
        let retainedOrigin = try XCTUnwrap(source.actions.first { $0.id == ids[1] }?.origin)
        let result = try source.settingAction(nil, at: .init(profileID: AppProfile.defaultID, region: nil, slot: .dial(ids[0])))
        XCTAssertEqual(result.defaultProfile.dial?.actionIDs, [ids[1]])
        XCTAssertEqual(result.actions.first { $0.id == ids[1] }?.origin, retainedOrigin)
        XCTAssertNil(result.action(ids[0]))
        try ConfigurationValidator.validate(result)
    }

    func testForeignAuthorRequirementsRejectEnabledAndDisabledOwnersWithoutRepair() throws {
        let source = SpiraConfiguration.demo
        let foreign = try XCTUnwrap(source.defaultProfile.dial?.localActions.first)
        for disabled in [false, true] {
            var invalid = source
            var binding = try XCTUnwrap(invalid.defaultProfile.edges[.top]?.settings)
            binding.editingPolicy.actionRequirements[foreign.id] = foreign.configuration
            invalid.profiles[0].edges[.top] = disabled ? .disabled(binding) : .custom(binding)
            XCTAssertThrowsError(try ConfigurationValidator.validate(invalid))
            XCTAssertThrowsError(try JSONEncoder().encode(invalid))
            let data = try JSONEncoder().encode(source)
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            // Bypass the document encoder only to construct invalid input bytes for reader rejection.
            object["profiles"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(invalid.profiles))
            let rejected = try JSONSerialization.data(withJSONObject: object)
            XCTAssertThrowsError(try JSONDecoder().decode(SpiraConfiguration.self, from: rejected))
            XCTAssertThrowsError(try ConfigurationRecovery.candidate(rejected))
        }
    }
}
