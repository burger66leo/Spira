import XCTest

@MainActor final class ActionCompositionTests: XCTestCase {
    private final class Memory {
        var configuration: SpiraConfiguration
        init(configuration: SpiraConfiguration = .demo) { self.configuration = configuration }
        var writes = 0
        var rejects = false
        var dependencies: SettingsDependencies {
            .init(load: { self.configuration }, configurationAccess: .memory(load: { self.configuration }, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous
                guard previous == self.configuration else { throw ConfigurationStorageError.conflict }
                if self.rejects { throw CocoaError(.fileWriteNoPermission) }
                try ConfigurationValidator.validate(next)
                self.configuration = next; self.writes += 1
            }), chooseApplication: { nil }, contentCatalog: { config, locale, _ in try .fixture(configuration: config, locale: locale) })
        }
    }
    func testCompositionAdmissionKeepsSourceRulesAndOpeningNeverWrites() throws {
        for source in 0..<4 {
            let memory = Memory()
            var binding = memory.configuration.defaultProfile.gestureBindings[0]
            if source == 1 || source == 2 { binding.editingPolicy = .unrestricted }
            if source == 2 { binding.armingSeconds = 0.2 }
            if source == 3 { binding.origin = .init(packageID: "missing.package", packageVersion: "1.0.0", contentKind: .gesture, contentID: "missing") }
            memory.configuration.profiles[0].storeGesture(binding)
            let model = SettingsFeatureModel(dependencies: memory.dependencies)
            let before = model.configuration
            model.composeAction(.stage(0, negative: false), profileID: model.selectedProfileID, region: .top)
            XCTAssertEqual(model.presentedSheet != nil, source == 1 || source == 2)
            model.dismissSheet()
            model.composeTap(binding, profileID: model.selectedProfileID)
            XCTAssertNil(model.presentedSheet)
            if let prepared = GestureOperation.tap.preparing(binding) {
                model.composeTap(prepared, profileID: model.selectedProfileID)
                XCTAssertEqual(try context(model).preparedBinding, prepared)
                model.dismissSheet()
            }
            XCTAssertEqual(model.configuration, before)
            XCTAssertEqual(memory.configuration, before)
            XCTAssertEqual(memory.writes, 0)
        }
    }
    func testShuttleCompositionIsUnavailableForEdges() async throws {
        let memory = Memory(), model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.gesture("top"))
        let before = model.configuration
        model.composeAction(.shuttle(.reverse), profileID: model.selectedProfileID, region: .top)
        XCTAssertNil(model.presentedSheet)
        XCTAssertEqual(model.configuration, before)
        XCTAssertEqual(memory.writes, 0)
    }
    private func context(_ model: SettingsFeatureModel) throws -> ActionComposition {
        guard case .composition(let context) = model.presentedSheet else { throw ConfigurationOperationError.invalidFormat }
        return context
    }
    private func website() -> SpiraAction {
        .init(name: "Open URL", icon: "link", configuration: .openURL("https://example.com"), builtInName: .actionOpenURL)
    }
    func testOpeningAndCancellingDraftDoesNotCreateSettings() async throws {
        let memory = Memory(), model = SettingsFeatureModel(dependencies: memory.dependencies)
        let before = memory.configuration
        model.composeAction(.dial(nil), profileID: model.selectedProfileID)
        XCTAssertNil(try context(model).action)
        XCTAssertEqual(model.configuration, before)
        XCTAssertEqual(memory.writes, 0)
        model.dismissSheet()
        XCTAssertNil(model.presentedSheet)
        XCTAssertEqual(memory.configuration, before)
    }
    func testConfirmationCommitsPlacementAndSettingsTogetherAndGeneratesName() async throws {
        let memory = Memory(), model = SettingsFeatureModel(dependencies: memory.dependencies)
        model.composeAction(.dial(nil), profileID: model.selectedProfileID)
        let context = try context(model)
        let saved = await model.saveComposition(website(), context: context)
        XCTAssertTrue(saved)
        XCTAssertEqual(memory.writes, 1)
        let id = try XCTUnwrap(memory.configuration.defaultProfile.dial?.actionIDs.last)
        XCTAssertEqual(memory.configuration.action(id)?.name, "example.com")
        XCTAssertEqual(memory.configuration.action(id)?.configuration, website().configuration)
        XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: JSONEncoder().encode(memory.configuration)), memory.configuration)
    }
    func testFailedAndStaleSubmissionDoNotPublishDraftAndRetryIsExplicit() async throws {
        let memory = Memory(), model = SettingsFeatureModel(dependencies: memory.dependencies)
        let before = memory.configuration
        model.composeAction(.dial(nil), profileID: model.selectedProfileID); let context = try context(model)
        memory.rejects = true
        let rejected = await model.saveComposition(website(), context: context)
        XCTAssertFalse(rejected); XCTAssertEqual(model.configuration, before)
        XCTAssertEqual(memory.writes, 0)
        memory.rejects = false
        await model.setDialHapticEnabled(false, profileID: model.selectedProfileID)
        let stale = await model.saveComposition(website(), context: context)
        XCTAssertFalse(stale)
        XCTAssertEqual(memory.writes, 1)
        XCTAssertFalse(model.configuration.actions.contains { $0.configuration == website().configuration })
    }
    func testCustomProfileCopiesTheWholeGestureAndRestoreDropsItsSettings() async throws {
        let memory = Memory(configuration: .withSampleAppDials), model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.profile("safari"))
        let global = model.configuration.defaultProfile.gestureBindings[0]
        let changed = await model.setGestureMode(.custom, for: .top, profileID: model.selectedProfileID)
        XCTAssertTrue(changed)
        let custom = try XCTUnwrap(model.profile.gestureBindings.first)
        XCTAssertTrue(Set(custom.referencedActionIDs).isDisjoint(with: global.referencedActionIDs))
        let owned = Set(custom.referencedActionIDs)
        let restored = await model.setGestureMode(.inherit, for: .top, profileID: model.selectedProfileID)
        XCTAssertTrue(restored)
        XCTAssertFalse(model.configuration.actions.contains { owned.contains($0.id) })
        XCTAssertEqual(model.gestures.first { $0.startRegion == .top }, global)
    }
    func testTapCannotBePreparedOrComposedOnAnEdge() async throws {
        let memory = Memory(), model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.gesture("top"))
        let before = model.configuration
        let binding = try XCTUnwrap(model.selectedGesture)
        XCTAssertNil(GestureOperation.tap.preparing(binding))
        model.composeAction(.tap(nil), profileID: model.selectedProfileID, region: .top)
        XCTAssertNil(model.presentedSheet)
        XCTAssertEqual(model.configuration, before)
        XCTAssertEqual(memory.writes, 0)
    }
    func testPresetCollectionEditsDoNotInvalidateDraftAndNeverLinkAppliedAction() async throws {
        let memory = Memory(), model = SettingsFeatureModel(dependencies: memory.dependencies)
        model.composeAction(.dial(nil), profileID: model.selectedProfileID); let draftContext = try context(model)
        let profiles = model.configuration.profiles
        let saved = await model.saveActionPreset(website(), name: "Work")
        XCTAssertTrue(saved)
        XCTAssertEqual(model.configuration.profiles, profiles)
        let preset = try XCTUnwrap(model.configuration.savedActionPresets.first)
        let applied = await model.saveComposition(preset.instantiate(), context: draftContext)
        XCTAssertTrue(applied)
        let localID = try XCTUnwrap(model.configuration.defaultProfile.dial?.actionIDs.last)
        let local = try XCTUnwrap(model.configuration.actions.first { $0.id == localID })
        XCTAssertNotEqual(localID, preset.action.id)
        var changed = website(); changed.configuration = .openURL("https://other.example")
        let updated = await model.saveActionPreset(changed, name: "Updated", replacing: preset.id)
        XCTAssertTrue(updated)
        let renamed = await model.renameActionPreset(preset.id, name: "Renamed")
        XCTAssertTrue(renamed)
        let removed = await model.removeActionPreset(preset.id)
        XCTAssertTrue(removed)
        XCTAssertEqual(model.configuration.actions.first { $0.id == localID }, local)
        XCTAssertTrue(model.configuration.savedActionPresets.isEmpty)
        try ConfigurationValidator.validate(model.configuration)
    }
    func testWindowPresetCanPopulateDialAndStageWithIndependentCopies() async throws {
        let memory = Memory(), model = SettingsFeatureModel(dependencies: memory.dependencies)
        let window = try XCTUnwrap(model.configuration.action("window.leftHalf"))
        XCTAssertTrueValue(await model.saveActionPreset(window, name: "Shared window"))
        let preset = try XCTUnwrap(model.configuration.savedActionPresets.first)
        model.composeAction(.dial(nil), profileID: model.selectedProfileID); let dialContext = try context(model)
        XCTAssertTrueValue(await model.saveComposition(preset.instantiate(), context: dialContext)); model.dismissSheet()
        let dialID = try XCTUnwrap(model.configuration.defaultProfile.dial?.actionIDs.last)
        let top = try XCTUnwrap(model.gestures.first { $0.startRegion == .top })
        XCTAssertTrueValue(await model.convertToCustom(top, profileID: model.selectedProfileID))
        model.composeAction(.stage(0, negative: true), profileID: model.selectedProfileID, region: .top); let stageContext = try context(model)
        XCTAssertTrueValue(await model.saveComposition(preset.instantiate(), context: stageContext)); model.dismissSheet()
        let stageID = try XCTUnwrap(model.gestures.first { $0.startRegion == .top }?.negativeActionIDs.first)
        XCTAssertEqual(Set([dialID, stageID, preset.action.id]).count, 3)
        for id in [dialID, stageID] { XCTAssertEqual(model.configuration.action(id)?.configuration, window.configuration) }
        var edited = try XCTUnwrap(model.configuration.action(stageID))
        edited.configuration = .windowCommand(.rightHalf)
        XCTAssertTrueValue(await model.updateAction(edited))
        XCTAssertEqual(model.configuration.action(dialID)?.configuration, window.configuration)
        XCTAssertEqual(model.configuration.savedActionPresets.first, preset)
        XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: JSONEncoder().encode(model.configuration)), model.configuration)
    }
    func testPresetWriteFailureAndChangedPlacementDoNotPublishPartialDraft() async throws {
        let memory = Memory(), model = SettingsFeatureModel(dependencies: memory.dependencies)
        model.composeAction(.dial(nil), profileID: model.selectedProfileID); let draftContext = try context(model)
        let before = model.configuration
        memory.rejects = true
        let failed = await model.saveActionPreset(website(), name: "Work")
        XCTAssertFalse(failed); XCTAssertEqual(model.configuration, before)
        memory.rejects = false
        let saved = await model.saveActionPreset(website(), name: "Work"); XCTAssertTrue(saved)
        await model.setDialHapticEnabled(false, profileID: model.selectedProfileID)
        let stale = await model.saveComposition(website(), context: draftContext)
        XCTAssertFalse(stale)
        XCTAssertEqual(model.configuration.savedActionPresets.count, 1)
        XCTAssertFalse(model.configuration.actions.contains { $0.configuration == website().configuration })
    }
    func testPresetCapabilityProviderAndRedactedDraftPreparation() {
        let scalar = SavedActionPreset(name: "Volume", action: .init(name: "Volume", icon: "speaker", configuration: .volume))
        XCTAssertFalse(scalar.supports(capability: .oneShot, raycastOnly: false))
        XCTAssertTrue(scalar.supports(capability: .continuous, raycastOnly: false))
        let url = SavedActionPreset(name: "Website", action: website())
        XCTAssertFalse(url.supports(capability: .oneShot, raycastOnly: true))
        let redacted = SavedActionPreset(name: "Local website", action: .init(name: "Website", icon: "link", configuration: .needsLocalSetup(.openURL), isEnabled: false))
        XCTAssertTrue(redacted.supports(capability: .oneShot, raycastOnly: false))
        XCTAssertFalse(redacted.instantiate().isConfigured)
        XCTAssertTrue(redacted.instantiate().isEnabled)
        XCTAssertNotEqual(url.instantiate().id, url.instantiate().id)
        XCTAssertNil(url.instantiate().templateSlot)
    }

}
