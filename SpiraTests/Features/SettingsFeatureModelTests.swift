import AppKit
import Observation
import os
import XCTest
import SpiraExtensionKit

@MainActor final class SettingsFeatureModelTests: XCTestCase {
    private final class Memory {
        var configuration: SpiraConfiguration
        init(configuration: SpiraConfiguration = .demo) { self.configuration = configuration }
        var rejectWrites = false
        var writes = 0
        var dependencies: SettingsDependencies {
            SettingsDependencies(load: { self.configuration }, configurationAccess: .memory(load: { self.configuration }, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous
                guard self.configuration == previous else { throw ConfigurationStorageError.conflict }
                if self.rejectWrites { throw ConfigurationError.invalid("Test write failure") }
                try ConfigurationValidator.validate(next)
                self.configuration = next; self.writes += 1
            }), chooseApplication: { nil },
                contentCatalog: { config, locale, _ in try .fixture(configuration: config, locale: locale) })
        }
    }
    func testSavingPresetFreezesOwningGestureScopeBeforeAllocatingNewIdentity() async throws {
        let memory = Memory(configuration: .withSampleAppDials)
        // Create a restricted owner with universal operations.
        var binding = try InteractionOwnership.copy(XCTUnwrap(memory.configuration.defaultProfile.gestureBindings.first)).0
        binding.scope = .applications(bundleIdentifiers: ["com.apple.Safari"])
        memory.configuration.profiles[1].storeGesture(binding)
        let owned = try XCTUnwrap(memory.configuration.profiles[1].gestureBindings.first?.localActions.first)
        XCTAssertEqual(owned.scope, .universal)
        let model = SettingsFeatureModel(dependencies: memory.dependencies)
        XCTAssertTrueValue(await model.saveActionPreset(owned, name: "Scoped copy"))
        let saved = try XCTUnwrap(memory.configuration.savedActionPresets.last)
        XCTAssertNotEqual(saved.action.id, owned.id)
        XCTAssertEqual(saved.action.scope, .applications(bundleIdentifiers: ["com.apple.Safari"]))
        XCTAssertThrowsError(try memory.configuration.settingAction(saved.action,
            at: .init(profileID: AppProfile.defaultID, region: nil, slot: .dial(nil))))
    }

    private func localDependencies(_ memory: Memory) -> SettingsDependencies {
        var dependencies = memory.dependencies
        dependencies.contentCatalog = { config, locale, host in
            try .init(configuration: config, sources: .app, locale: locale, hostVersion: host)
        }
        return dependencies
    }

    private func windowPackage() -> ExtensionPackage {
        OwnedInteractionFixture.windowPackage(id: "org.example.window-package", configurationID: "workspace")
    }
    private func windowOfferDependencies(_ memory: Memory) -> SettingsDependencies {
        var dependencies = memory.dependencies
        let package = windowPackage()
        dependencies.contentCatalog = { config, locale, host in
            try .init(configuration: config, sources: .init(offers: [package]), locale: locale, hostVersion: host)
        }
        return dependencies
    }

    private func presetPackage() -> ExtensionPackage {
        OwnedInteractionFixture.windowPackage(id: "org.example.window-preset", configurationID: "window-preset", scope: .applications(bundleIdentifiers: ["org.example.editor"]))
    }
    private func windowPreset() -> PackageConfigurationDefinition {
        let unit = try! NativeContentPackage.imported(presetPackage(), locale: "en")
        return unit.application(for: unit.configurations[0])
    }
    private func presetDependencies(_ memory: Memory) -> SettingsDependencies {
        memory.configuration = try! GestureConfigurationCommand.storePackage(presetPackage()).applying(to: memory.configuration)
        return memory.dependencies
    }

    func testEdgeEditorSavesOnlyTheAddressedSize() async throws {
        let memory = Memory(configuration: .withSampleAppDials)
        let model = SettingsFeatureModel(dependencies: memory.dependencies)
        let safari = try XCTUnwrap(memory.configuration.profiles.first(where: { $0.bundleIdentifier == "com.apple.Safari" }))
        let left = memory.configuration.defaultProfile.edges[.left]?.settings?.triggerSize
        var top = try XCTUnwrap(model.gestures.first { $0.startRegion == .top })
        top.triggerSize = .init(depth: 0.1, length: 0.4)
        XCTAssertTrueValue(await model.updateGesture(top, profileID: AppProfile.defaultID))
        XCTAssertEqual(memory.configuration.defaultProfile.edges[.top]?.settings?.triggerSize, top.triggerSize)
        XCTAssertEqual(memory.configuration.defaultProfile.edges[.left]?.settings?.triggerSize, left)
        await model.requestNavigation(.profile(safari.id))
        XCTAssertEqual(model.gestures.first { $0.startRegion == .top }?.triggerSize, top.triggerSize)
        XCTAssertNil(memory.configuration.profiles.first { $0.id == safari.id }?.edges[.top])
        let writes = memory.writes
        top.triggerSize.depth = 2
        XCTAssertFalseValue(await model.updateGesture(top, profileID: AppProfile.defaultID))
        XCTAssertEqual(memory.writes, writes)
    }

    func testDialTogglePreservesMixedContentsAndInheritedAppOverride() async throws {
        let memory = Memory(configuration: .withSampleAppDials), packageID = "org.example.related"
        memory.configuration.profiles[0].fixtureDial { dial in
            dial.origin = .init(packageID: packageID, packageVersion: "1.0.0", contentKind: .gesture, contentID: "dial")
            dial.localActions[0].isEnabled = false
        }
        // A mode-only App override still uses Global content, not another local copy.
        memory.configuration.profiles[1].dialOverride = .disabled(nil)
        let model = SettingsFeatureModel(dependencies: memory.dependencies)
        let before = memory.configuration
        let dial = try XCTUnwrap(before.defaultProfile.dial)
        for enabled in [false, true] {
            let previous = memory.configuration
            let expected = try ConfigurationPlanner.prepare([.dialEnabled(profileID: AppProfile.defaultID, enabled: enabled)], in: previous).candidate
            await model.setDialEnabled(enabled, profileID: AppProfile.defaultID)
            XCTAssertEqual(memory.configuration, expected)
            XCTAssertEqual(memory.configuration.defaultProfile.dial, dial)
            XCTAssertEqual(model.configuration.relatedSettings(toPackageID: packageID).first?.storedEnabled, enabled)
            XCTAssertEqual(memory.configuration.profiles[1].dialOverride, .disabled(nil))
        }
        let accepted = memory.configuration
        memory.rejectWrites = true
        await model.setDialEnabled(false, profileID: AppProfile.defaultID)
        XCTAssertEqual(model.configuration, accepted)
        XCTAssertEqual(memory.configuration, accepted)
    }

    func testCapturedDialDestinationSurvivesNavigationBeforeDispatch() async throws {
        let memory = Memory(configuration: .withSampleAppDials)
        let model = SettingsFeatureModel(dependencies: memory.dependencies)
        let before = model.configuration
        let captured = model.selectedProfileID
        let dispatch = { await model.setDialEnabled(false, profileID: captured) }
        await model.requestNavigation(.profile("safari"))
        await dispatch()
        XCTAssertFalse(model.configuration.defaultProfile.isDialEnabled)
        XCTAssertEqual(model.configuration.profiles[1], before.profiles[1])
        XCTAssertEqual(model.selectedProfileID, "safari")
        XCTAssertEqual(memory.writes, 1)
    }

    func testWindowAndVolumeCoreAreAvailableAndUnmigratedOffersAreClosed() {
        let memory = Memory(), model = SettingsFeatureModel(dependencies: localDependencies(memory))
        XCTAssertEqual(model.packageUnits.map(\.id), AppPackageResources.initialPackages.map { $0.manifest.id })
        XCTAssertEqual(Set(model.localPackageOffers.map(\.id)), Set(AppPackageResources.allPackages.map { $0.manifest.id }))
        XCTAssertTrue(model.templateDefinitions.allSatisfy { ["app.spira.windows", "app.spira.values", "app.spira.resolve", "app.spira.shortcuts", "app.spira.finder", "app.spira.starter", "app.spira.safari"].contains($0.reference.source.packageID) })
        XCTAssertEqual(memory.writes, 0)
    }

    func testOfflineInstallFailureAndStaleReviewNeverPublishSource() async throws {
        let memory = Memory(), model = SettingsFeatureModel(dependencies: windowOfferDependencies(memory))
        let package = try XCTUnwrap(model.localPackageOffers.map(\.package).first)
        await model.reviewLocalPackage(package)
        guard case .authorSource(let review) = model.presentedSheet else { return XCTFail("Missing review") }
        memory.rejectWrites = true
        XCTAssertFalseValue(await model.confirmAuthorSource(review))
        XCTAssertNil(model.localPackageOffers.first { $0.id == package.manifest.id }?.installed)
        XCTAssertEqual(memory.writes, 0)
        memory.rejectWrites = false
        memory.configuration.profiles[0].isEnabled.toggle()
        XCTAssertFalseValue(await model.confirmAuthorSource(review))
        XCTAssertEqual(memory.configuration.sourcePackages, SpiraConfiguration.demo.sourcePackages)
        XCTAssertEqual(memory.writes, 0)
    }

    func testBuiltInAddWritesOnlyTheDisplayedOfferAndOpensItsDetail() async throws {
        let memory = Memory()
        let model = SettingsFeatureModel(dependencies: localDependencies(memory))
        let initial = memory.configuration
        let offer = try XCTUnwrap(model.localPackageOffers.first { $0.id == AppPackageResources.codex.manifest.id })
        memory.rejectWrites = true
        XCTAssertFalseValue(await model.addBuiltInPackage(offer, previous: initial))
        XCTAssertEqual(memory.configuration, initial)
        XCTAssertNotNil(model.message)
        memory.rejectWrites = false
        XCTAssertTrueValue(await model.addBuiltInPackage(offer, previous: initial))
        XCTAssertNil(model.presentedSheet)
        XCTAssertEqual(model.librarySelection, .package(offer.id))
        XCTAssertEqual(memory.configuration.profiles, initial.profiles)
        XCTAssertEqual(memory.configuration.sourceEntries.last?.acquisition, .appResource)
        XCTAssertEqual(memory.configuration.sourceEntries.last?.package, offer.package)
        XCTAssertFalseValue(await model.addBuiltInPackage(offer, previous: initial))
        XCTAssertEqual(memory.writes, 1)
    }

    func testBuiltInAddRejectsChangedOrUnavailableOfferWithoutWriting() async throws {
        let memory = Memory()
        var package = AppPackageResources.codex
        var dependencies = localDependencies(memory)
        dependencies.contentCatalog = { configuration, locale, host in
            try .init(configuration: configuration, sources: .init(offers: [package]), locale: locale, hostVersion: host)
        }
        let model = SettingsFeatureModel(dependencies: dependencies)
        let displayed = try XCTUnwrap(model.localPackageOffers.first)
        package.manifest.minimumHostVersion = "99.0.0"
        XCTAssertFalseValue(await model.addBuiltInPackage(displayed, previous: model.configuration))
        let incompatibleModel = SettingsFeatureModel(dependencies: dependencies)
        let unavailable = try XCTUnwrap(incompatibleModel.localPackageOffers.first)
        XCTAssertNotEqual(unavailable.state, .available)
        XCTAssertFalseValue(await incompatibleModel.addBuiltInPackage(unavailable, previous: incompatibleModel.configuration))
        XCTAssertEqual(memory.writes, 0)
    }

    func testBatchPackageUpdateReviewsAndCommitsOnlyInstalledBuiltInOffers() async throws {
        let windows = AppPackageResources.windows
        let values = AppPackageResources.values
        let calendar = AppPackageResources.caldays
        let builtIn = [windows, values]
        var initial = SpiraConfiguration.demo
        for package in builtIn + [calendar] {
            var installed = package
            installed.manifest.version = "1.0.0"
            initial.sourceEntries.removeAll { $0.package.manifest.id == package.manifest.id }
            initial.sourceEntries.append(.init(package: installed, acquisition: package == calendar ? .externalFile : .appResource))
        }
        let memory = Memory(configuration: initial)
        let model = SettingsFeatureModel(dependencies: localDependencies(memory))
        let updates = model.builtInPackageUpdates
        XCTAssertEqual(updates.map(\.package), builtIn)
        await model.reviewBuiltInPackageUpdates(updates)
        guard case .builtInPackageUpdates(let initialReview) = model.presentedSheet else { return XCTFail("Missing batch review") }
        XCTAssertEqual(memory.writes, 0)

        memory.configuration.profiles[0].setDialEnabled(!memory.configuration.profiles[0].isDialEnabled)
        let updatedSettings = memory.configuration
        XCTAssertFalseValue(await model.confirmBuiltInPackageUpdates(initialReview))
        XCTAssertEqual(memory.writes, 0)
        XCTAssertNil(model.presentedSheet)
        XCTAssertEqual(memory.configuration, updatedSettings)

        await model.reviewBuiltInPackageUpdates(model.builtInPackageUpdates)
        guard case .builtInPackageUpdates(let review) = model.presentedSheet else { return XCTFail("Missing refreshed batch review") }
        XCTAssertTrueValue(await model.confirmBuiltInPackageUpdates(review))
        XCTAssertEqual(memory.writes, 1)
        XCTAssertEqual(memory.configuration.profiles, updatedSettings.profiles)
        XCTAssertEqual(memory.configuration.sourceEntries.filter { $0.acquisition == .externalFile },
                       initial.sourceEntries.filter { $0.acquisition == .externalFile })
        XCTAssertTrue(builtIn.allSatisfy { memory.configuration.sourcePackages.contains($0) })
        XCTAssertTrue(model.builtInPackageUpdates.isEmpty)
        XCTAssertNil(model.presentedSheet)
        XCTAssertNil(model.librarySelection)
    }

    private func codexApplication(_ model: SettingsFeatureModel) throws -> StandaloneDialApplication {
        let package = try XCTUnwrap(model.packageUnits.first { $0.id == AppPackageResources.codex.manifest.id })
        let dial = try XCTUnwrap(package.gestures.first(where: \.isDial))
        return try XCTUnwrap(StandaloneDialApplication(package: package, definition: dial, previous: model.configuration))
    }

    func testStandaloneDialUsesStoredOwnershipAndEnablesDialWhileRetainingHaptics() async throws {

        let empty = DialConfiguration(actionIDs: [], hapticEnabled: false)
        let oldAction = SpiraAction(id: "old-terminal", name: "Toggle Terminal",
            configuration: .keyboardShortcut(.init(keyCode: 38, modifiers: [.control], display: "⌃J")), isEnabled: false)
        let filled = DialConfiguration(actionIDs: [oldAction.id], localActions: [oldAction], hapticEnabled: false)
        let cases: [(ProfileOverride<DialConfiguration>?, replace: Bool)] = [
            (nil, false), (.inherit, false), (.custom(empty), true), (.custom(filled), true),
            (.disabled(filled), true), (.disabled(nil), false)
        ]
        for (override, replace) in cases {
            var baseline = SpiraConfiguration.demo
            baseline.profiles[0].setDialEnabled(false)
            baseline = try PackageSourceLifecycle.storing(AppPackageResources.codex, in: baseline, acquisition: .appResource)
            if let override {
                baseline.profiles.append(.init(id: "codex-test", bundleIdentifier: "com.openai.codex", dialOverride: override, isEnabled: false))
            }
            let memory = Memory(configuration: baseline)
            let model = SettingsFeatureModel(dependencies: localDependencies(memory))
            let context = try codexApplication(model)
            let effective = try XCTUnwrap(context.effectiveDial)
            XCTAssertEqual(context.replacesStoredDial, replace)
            if replace {
                XCTAssertFalseValue(await model.applyStandaloneDial(context))
                let prepared = await model.prepareStandaloneDialReplacement(context)
                let review = try XCTUnwrap(prepared)
                XCTAssertEqual(memory.writes, 0)
                XCTAssertTrueValue(await model.confirmStandaloneDialReplacement(review, context: context))
                XCTAssertEqual(memory.configuration, review.prepared.candidate)
            } else {
                XCTAssertTrueValue(await model.applyStandaloneDial(context))
            }
            let profile = try XCTUnwrap(memory.configuration.profiles.first { $0.bundleIdentifier == context.bundleID })
            XCTAssertTrue(profile.isDialEnabled)
            XCTAssertEqual(profile.dial?.hapticEnabled, effective.configuration.hapticEnabled)
            XCTAssertEqual(profile.isEnabled, override == nil)
            XCTAssertTrue(context.matchesSavedDial(in: memory.configuration))
            XCTAssertEqual(memory.configuration.profiles.filter { $0.bundleIdentifier != context.bundleID },
                           baseline.profiles.filter { $0.bundleIdentifier != context.bundleID })
            XCTAssertEqual(memory.writes, 1)
            XCTAssertFalseValue(await model.applyStandaloneDial(context))
            XCTAssertEqual(memory.writes, 1)
        }
    }

    func testStaleStandaloneDialApplyRefreshesToReplacementWithoutWriting() async throws {
        let baseline = try PackageSourceLifecycle.storing(AppPackageResources.codex, in: .demo, acquisition: .appResource)
        let memory = Memory(configuration: baseline)
        let model = SettingsFeatureModel(dependencies: localDependencies(memory))
        let apply = try codexApplication(model)
        memory.configuration.profiles.append(.init(id: "concurrent", bundleIdentifier: apply.bundleID,
            dialOverride: .custom(.init(actionIDs: [])), isEnabled: true))
        XCTAssertFalseValue(await model.applyStandaloneDial(apply))
        XCTAssertEqual(memory.writes, 0)
        XCTAssertTrue(try codexApplication(model).replacesStoredDial)

        let replace = try codexApplication(model)
        let prepared = await model.prepareStandaloneDialReplacement(replace)
        let review = try XCTUnwrap(prepared)
        memory.configuration.profiles[0].isEnabled.toggle()
        XCTAssertFalseValue(await model.confirmStandaloneDialReplacement(review, context: replace))
        XCTAssertEqual(memory.writes, 0)
    }

    func testStandaloneDialReplacementSheetWaitsForConfirmation() async throws {
        var baseline = try PackageSourceLifecycle.storing(AppPackageResources.codex, in: .demo, acquisition: .appResource)
        baseline.profiles.append(.init(id: "codex-test", bundleIdentifier: "com.openai.codex",
            dialOverride: .disabled(.init(actionIDs: [])), isEnabled: true))
        let memory = Memory(configuration: baseline)
        let model = SettingsFeatureModel(dependencies: localDependencies(memory))
        let template = TemplateLibraryItem.template(try codexApplication(model).definition.reference)

        model.beginTemplateUse(template)
        guard case .standaloneDialUse(let context) = model.presentedSheet else {
            return XCTFail("Expected the Dial template sheet")
        }
        XCTAssertTrue(context.replacesStoredDial)
        XCTAssertEqual(context.actions.count, 5)
        XCTAssertEqual(memory.writes, 0)

        model.dismissSheet()
        await model.submitStandaloneDial(context)
        XCTAssertEqual(memory.writes, 0)

        model.beginTemplateUse(template)
        await model.submitStandaloneDial(context)
        XCTAssertNil(model.presentedSheet)
        XCTAssertTrue(context.matchesSavedDial(in: memory.configuration))
        XCTAssertEqual(memory.writes, 1)
    }

    func testBuiltInAddReconcilesOriginalRequestWithoutRepeatingWrite() async throws {
        let memory = Memory()
        var dependencies = localDependencies(memory)
        let perform = dependencies.configurationAccess.perform
        let requestID = UUID()
        var receiptStatus = ConfigurationWriteOutcome.Status.inProgress
        var receipts: [UUID] = []
        dependencies.configurationAccess.perform = { operations, previous, catalog in
            _ = try await perform(operations, previous, catalog)
            throw SettingsWriteOutcomeUnknown(requestID: requestID)
        }
        dependencies.configurationAccess.writeResult = { id in
            receipts.append(id)
            return .init(status: receiptStatus)
        }
        let model = SettingsFeatureModel(dependencies: dependencies)
        let base = model.configuration
        let offer = try XCTUnwrap(model.localPackageOffers.first { $0.id == AppPackageResources.codex.manifest.id })
        XCTAssertFalseValue(await model.addBuiltInPackage(offer, previous: base))
        XCTAssertEqual(model.unknownWriteRequestID, requestID)
        XCTAssertFalseValue(await model.addBuiltInPackage(offer, previous: base))
        await model.reviewLatestSettings()
        XCTAssertEqual(model.unknownWriteRequestID, requestID)
        receiptStatus = .unavailable
        await model.reviewLatestSettings()
        XCTAssertNil(model.unknownWriteRequestID)
        XCTAssertEqual(model.librarySelection, .package(offer.id))
        XCTAssertEqual(receipts, [requestID, requestID])
        XCTAssertEqual(memory.writes, 1)
    }

    func testResolvePackageHasSettingsEntryPoint() {
        let memory = Memory(), model = SettingsFeatureModel(dependencies: localDependencies(memory))
        let before = memory.configuration
        XCTAssertFalse(model.packageUnits.contains { $0.id == "app.spira.resolve" })
        XCTAssertTrue(model.localPackageOffers.contains { $0.id == "app.spira.resolve" })
        model.composePackageOperation("app.spira.resolve", operationID: "resolve.dial.split", slot: .dial(nil), profileID: model.selectedProfileID)
        XCTAssertNil(model.presentedSheet)
        XCTAssertEqual(memory.configuration, before)
        XCTAssertEqual(memory.writes, 0)
    }

    func testOptionalSourceUpdateDoesNotRewriteAppliedSettingsOrAllowCoreReplacement() throws {
        var configuration = SpiraConfiguration.demo
        let source = windowPackage()
        configuration = try PackageSourceLifecycle.storing(source, in: configuration)
        var newer = source; newer.manifest.version = "99.0.0"
        let updated = try PackageSourceLifecycle.storing(newer, in: configuration)
        XCTAssertEqual(updated.profiles, configuration.profiles)
        XCTAssertEqual(updated.sourcePackages, SpiraConfiguration.demo.sourcePackages + [newer])
        XCTAssertThrowsError(try PackageSourceLifecycle.storing(source, in: updated))
        XCTAssertThrowsError(try PackageSourceLifecycle.storing(AppPackageResources.windows, in: updated))
        try ConfigurationValidator.validate(updated)
    }

    func testImportedKitCompatibilityRouteRetainsImportedAttribution() async throws {
        let memory = Memory(), model = SettingsFeatureModel(dependencies: windowOfferDependencies(memory))
        await model.reviewLocalPackage(windowPackage())
        guard case .authorSource(let source) = model.presentedSheet else { return XCTFail("Missing source review") }
        XCTAssertTrueValue(await model.confirmAuthorSource(source))
        let unit = try XCTUnwrap(model.packageUnits.first { $0.id == "org.example.window-package" })
        let kit = try XCTUnwrap(unit.configurations.first)
        model.beginTemplateUse(.kit(unit.applicationID(for: kit)))
        guard case .appPresetUse(let context) = model.presentedSheet else { return XCTFail("Missing kit review") }
        let reviewPrepared = await model.reviewAppPreset(context, choices: .init(edges: [.top], dial: true, destination: .global))
        let review = try XCTUnwrap(reviewPrepared)
        XCTAssertTrueValue(await model.confirmAppPreset(review, context: context))
        let importedOrigins = memory.configuration.actions.compactMap(\.origin).filter { $0.packageID == unit.id }
        XCTAssertFalse(importedOrigins.isEmpty)
        XCTAssertEqual(memory.configuration.sourceEntries.first { $0.package.manifest.id == unit.id }?.acquisition, .appResource)
    }

    func testLocalReviewRechecksCandidateAndHostBeforePresenting() async throws {
        let memory = Memory()
        var candidate = windowPackage()
        var dependencies = localDependencies(memory)
        dependencies.contentCatalog = { config, locale, host in
            try .init(configuration: config, sources: .init(offers: [candidate]), locale: locale, hostVersion: host)
        }
        let model = SettingsFeatureModel(dependencies: dependencies)
        let original = candidate
        candidate.manifest.minimumHostVersion = "99.0.0"
        await model.reviewLocalPackage(original)
        XCTAssertNil(model.presentedSheet)
        await model.reviewLocalPackage(candidate)
        XCTAssertNil(model.presentedSheet)
        let incompatibleModel = SettingsFeatureModel(dependencies: dependencies)
        XCTAssertFalse(try XCTUnwrap(incompatibleModel.localPackageOffers.first).state.canReview)
        XCTAssertEqual(memory.writes, 0)
    }

    func testLibraryCatalogRebuildsOnlyWhenSourceOrLanguageChanges() throws {
        let previousLanguage = LocalizationContext.language.languageIdentifier
        defer { LocalizationContext.language.languageIdentifier = previousLanguage }
        LocalizationContext.language.languageIdentifier = "en"
        let memory = Memory()
        var dependencies = memory.dependencies
        var builds = 0
        let buildCatalog = dependencies.contentCatalog
        dependencies.contentCatalog = { config, locale, host in
            builds += 1
            return try buildCatalog(config, locale, host)
        }
        let model = SettingsFeatureModel(dependencies: dependencies)
        model.refresh()
        memory.configuration.profiles[0].edges.removeAll()
        model.refresh()
        XCTAssertEqual(model.configuration, memory.configuration)
        XCTAssertEqual(builds, 1)

        let package = windowPackage()
        memory.configuration.sourceEntries.append(.init(package: package, acquisition: .externalFile))
        model.refresh()
        XCTAssertTrue(model.packageUnits.contains { $0.id == package.manifest.id })
        XCTAssertEqual(builds, 2)

        LocalizationContext.language.languageIdentifier = "fr"
        model.refresh()
        model.refresh()
        let gesture = try XCTUnwrap(model.packageUnits.first { $0.id == package.manifest.id }?.gestures.first)
        XCTAssertEqual(gesture.locale, LocalizationContext.locale.identifier)
        XCTAssertEqual(builds, 3)
    }

    func testTemplateVisibilityPersistsWithoutChangingAppliedConfigurationOrCatalog() async throws {
        let memory = Memory()
        var hidden: Set<String> = []
        var dependencies = memory.dependencies
        dependencies.loadHiddenGestureTemplates = { hidden }
        dependencies.saveHiddenGestureTemplates = { hidden = $0 }
        let model = SettingsFeatureModel(dependencies: dependencies)
        let original = model.configuration
        let definitions = model.templateDefinitions
        let reference = try XCTUnwrap(definitions.first?.reference)
        await model.setTemplatesVisible(false, references: [reference])
        XCTAssertFalse(model.isTemplateVisible(reference))
        XCTAssertFalse(model.visibleTemplateDefinitions.contains { $0.reference == reference })
        XCTAssertEqual(model.templateDefinitions, definitions)
        XCTAssertEqual(model.configuration, original)
        XCTAssertEqual(memory.writes, 0)
        let newer = GestureSourceReference(source: .init(packageID: reference.source.packageID, packageVersion: "99.0.0", contentHash: reference.source.contentHash), gestureID: reference.gestureID)
        XCTAssertFalse(model.isTemplateVisible(newer))
        let reopened = SettingsFeatureModel(dependencies: dependencies)
        XCTAssertFalse(reopened.isTemplateVisible(reference))
        await reopened.setTemplatesVisible(true, references: [reference])
        XCTAssertTrue(hidden.isEmpty)
    }

    func testRejectedTemplateVisibilityWriteDoesNotPublishOrChangeGestures() async throws {
        let memory = Memory()
        var dependencies = memory.dependencies
        dependencies.saveHiddenGestureTemplates = { _ in throw ConfigurationStorageError.conflict }
        let model = SettingsFeatureModel(dependencies: dependencies)
        let reference = try XCTUnwrap(model.templateDefinitions.first?.reference)
        await model.setTemplatesVisible(false, references: [reference])
        XCTAssertTrue(model.isTemplateVisible(reference))
        XCTAssertNotNil(model.message)
        XCTAssertEqual(memory.writes, 0)
    }
    func testDocumentSharesAdmissionBetweenEditsAndRecoveryAndPublishesOnlyAfterAcknowledgement() async throws {
        var stored = SpiraConfiguration.demo
        var reply: CheckedContinuation<Void, Never>?, recoveries = 0
        let admitted = expectation(description: "Write admitted")
        var candidate = stored; candidate.profiles[0].setDialEnabled(!candidate.profiles[0].isDialEnabled)
        let document = SettingsDocumentModel(persistence: .init(load: { stored }, loadError: { nil },
            configurationAccess: .memory(load: { stored }, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous
                await withCheckedContinuation { reply = $0; admitted.fulfill() }; stored = next
            }),
            recoverConfiguration: { _ in recoveries += 1 }))
        let save = Task { await document.perform([.dialEnabled(profileID: AppProfile.defaultID, enabled: candidate.defaultProfile.isDialEnabled)]) }
        await fulfillment(of: [admitted], timeout: 2)
        XCTAssertTrue(document.isSaving)
        XCTAssertEqual(document.configuration, SpiraConfiguration.demo)
        let overlappingRecovery = await document.recoverConfiguration(.retry)
        XCTAssertFalse(overlappingRecovery); XCTAssertEqual(recoveries, 0)
        try XCTUnwrap(reply).resume()
        let accepted = await save.value
        XCTAssertTrue(accepted); XCTAssertEqual(document.configuration, candidate)
        XCTAssertFalse(document.isSaving); XCTAssertNil(document.message)
        let recovered = await document.recoverConfiguration(.retry)
        XCTAssertTrue(recovered); XCTAssertEqual(recoveries, 1)
    }
    func testPrimaryRailKeepsIndependentGestureAndDetailSelectionsWithoutWrites() async throws {
        let memory = Memory(configuration: .withSampleAppDials), model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.profile("safari"))
        await model.requestNavigation(.gesture("top"))
        let gesture = model.gestureSelection
        let item = TemplateLibraryItem.template(model.templateDefinitions[0].reference)
        await model.requestNavigation(.content(item))
        model.templateCenterQuery = "Volume"
        await model.requestNavigation(.primary(.gestures))
        XCTAssertEqual(model.primaryPage, .gestures)
        XCTAssertEqual(model.selectedProfileID, "safari"); XCTAssertEqual(model.gestureSelection, gesture)
        await model.requestNavigation(.primary(.details))
        XCTAssertEqual(model.section, .library); XCTAssertEqual(model.librarySelection, item)
        XCTAssertEqual(model.templateCenterQuery, "Volume")
        await model.requestNavigation(.detail(.permissions))
        await model.requestNavigation(.primary(.gestures))
        await model.requestNavigation(.primary(.details))
        XCTAssertEqual(model.section, .settings); XCTAssertEqual(model.detailPage, .permissions)
        XCTAssertEqual(memory.writes, 0)
    }
    func testPackageOperationDestinationKeepsNavigationAndSettingsUntilSave() async throws {
        let memory = Memory(configuration: .withSampleAppDials), model = SettingsFeatureModel(dependencies: memory.dependencies)
        let before = model.configuration
        model.beginPackageOperationUse("app.spira.windows", operationID: "window.leftHalf")
        guard case .operationUse(let selection) = model.presentedSheet else { return XCTFail("Missing destination selection") }
        let placement = try XCTUnwrap(selection.selection.placements(in: before, profileID: "safari").first { $0.slot == .dial(nil) })
        model.choosePackageOperationPlacement(placement, context: selection)
        guard case .composition(let editor) = model.presentedSheet else { return XCTFail("Missing ordinary editor") }
        XCTAssertEqual(model.selectedProfileID, AppProfile.defaultID)
        XCTAssertEqual(model.configuration, before); XCTAssertEqual(memory.writes, 0)
        XCTAssertTrueValue(await model.saveComposition(try XCTUnwrap(editor.seed), context: editor))
        let saved = try XCTUnwrap(model.configuration.profiles.first { $0.id == "safari" }?.dial?.localActions.last)
        XCTAssertEqual(saved.origin?.contentKind, .operation)
        XCTAssertEqual(saved.origin?.packageID, selection.selection.package.id)
        XCTAssertEqual(model.selectedProfileID, AppProfile.defaultID)
        XCTAssertEqual(memory.writes, 1)
    }
    func testDeferredRaycastSetupIsUnavailableFromPackagePicker() async throws {
        let memory = Memory(), model = SettingsFeatureModel(dependencies: memory.dependencies)
        model.addAction(profileID: model.selectedProfileID)
        guard case .composition(let editor) = model.presentedSheet else { return XCTFail("Missing editor") }
        XCTAssertFalse(model.packageOperationChoices(for: editor).contains { $0.package.id == "app.spira.raycast" })
        model.dismissSheet()
        model.beginPackageOperationUse("app.spira.raycast", operationID: "raycast.negative")
        XCTAssertNil(model.presentedSheet)
        model.composePackageOperation("app.spira.raycast", operationID: "raycast.negative", slot: .dial(nil), profileID: model.selectedProfileID)
        XCTAssertNil(model.presentedSheet)
        XCTAssertEqual(memory.writes, 0)
    }
    func testOrdinaryPickerOffersPackageCommandsAndManualReplacementDetachesOperationOrigin() async throws {
        let memory = Memory(), model = SettingsFeatureModel(dependencies: memory.dependencies)
        model.addAction(profileID: model.selectedProfileID)
        guard case .composition(let empty) = model.presentedSheet else { return XCTFail("Missing editor") }
        let choices = model.packageOperationChoices(for: empty)
        XCTAssertTrue(choices.allSatisfy { $0.action.capability == .oneShot })
        let choice = try XCTUnwrap(choices.first { $0.package.id == "app.spira.windows" && $0.operationID == "window.leftHalf" })
        model.chooseEditorPackageOperation(choice, context: empty)
        guard case .composition(let editor) = model.presentedSheet else { return XCTFail("Missing seeded editor") }
        XCTAssertEqual(memory.writes, 0)
        XCTAssertTrueValue(await model.saveComposition(try XCTUnwrap(editor.seed), context: editor))
        let saved = try XCTUnwrap(model.configuration.defaultProfile.dial?.localActions.last)
        XCTAssertNotNil(saved.origin)
        let localID = saved.id
        model.composeAction(.dial(localID), profileID: model.selectedProfileID)
        guard case .composition(let replacement) = model.presentedSheet else { return XCTFail("Missing replacement editor") }
        let personal = SpiraAction(name: "Personal", icon: "link", configuration: .openURL("https://example.com"))
        XCTAssertTrueValue(await model.saveComposition(personal, context: replacement))
        XCTAssertNil(model.configuration.actions.first { $0.id == localID }?.origin)
        XCTAssertEqual(model.configuration.actions.first { $0.id == localID }?.configuration, .openURL("https://example.com"))
    }
    func testImportedKitReviewUsesPersistedSourceWhenBrowseCatalogChanges() async throws {
        let memory = Memory()
        let package = windowPackage()
        memory.configuration.sourceEntries = [.init(package: package, acquisition: .externalFile)]
        let unit = try NativeContentPackage.imported(package, locale: "en")
        var units = [unit]
        var dependencies = memory.dependencies
        dependencies.contentCatalog = { config, locale, _ in units.isEmpty ? .empty : try .fixture(configuration: config, locale: locale, packages: units) }
        let model = SettingsFeatureModel(dependencies: dependencies)
        model.beginPackageKitUse(unit.id, kitID: unit.configurations[0].id)
        guard case .appPresetUse(let context) = model.presentedSheet else { return XCTFail("Missing kit review") }
        let reviewPrepared = await model.reviewAppPreset(context, choices: .init(edges: [.top], dial: true, destination: .global))
        let review = try XCTUnwrap(reviewPrepared)
        units = []
        XCTAssertTrueValue(await model.confirmAppPreset(review, context: context))
        XCTAssertEqual(memory.writes, 1)
        XCTAssertFalseValue(await model.confirmAppPreset(review, context: context))
        XCTAssertEqual(memory.writes, 1)
        XCTAssertTrue(model.configuration.actions.contains { $0.origin?.packageID == unit.id })
    }

    func testPackageRecipeReviewRejectsChangedCatalogEvenWhenRecipeIsUnchanged() async throws {
        let memory = Memory()
        let unit = try XCTUnwrap((try NativeContentCatalog(configuration: .demo, sources: .app, locale: "en", hostVersion: AuthoringCompatibility.minimumHostVersion)).packages.first { $0.id == "app.spira.windows" })
        var units = [unit]
        var dependencies = memory.dependencies
        dependencies.contentCatalog = { config, locale, _ in try .fixture(configuration: config, locale: locale, packages: units) }
        let model = SettingsFeatureModel(dependencies: dependencies)
        model.beginTemplateUse(.template(unit.gestures[0].reference))
        guard case .templateUse(let context) = model.presentedSheet else { return XCTFail("Missing recipe review") }
        let target = try XCTUnwrap(context.targets(in: .global).first)
        let reviewPrepared = await model.reviewTemplateUse(context, destination: .global, region: target.startRegion)
        let review = try XCTUnwrap(reviewPrepared)
        units = []
        XCTAssertFalseValue(await model.confirmTemplateUse(review, context: context))
        XCTAssertEqual(memory.writes, 0)
    }
    func testNewPackageEntrypointsRejectUnsupportedHostWithoutWrites() async throws {
        let memory = Memory()
        var package = windowPackage()
        package.manifest.id = "org.example.future-controls"
        package.manifest.minimumHostVersion = "28.0.0"
        memory.configuration.sourceEntries = [.init(package: package, acquisition: .externalFile)]
        var dependencies = memory.dependencies
        dependencies.authorHostVersion = AuthoringCompatibility.minimumHostVersion
        let model = SettingsFeatureModel(dependencies: dependencies)
        let unit = try XCTUnwrap(model.packageUnits.first { $0.id == package.manifest.id })
        model.beginPackageOperationUse(unit.id, operationID: unit.operations[0].id)
        XCTAssertNil(model.presentedSheet); XCTAssertNotNil(model.message)
        model.beginTemplateUse(.template(unit.gestures[0].reference))
        XCTAssertNil(model.presentedSheet)
        XCTAssertFalseValue(await model.applyGesture(unit.gestures[0].reference, to: model.gestures[0], profileID: model.selectedProfileID))
        let context = ActionComposition(placement: .init(profileID: AppProfile.defaultID, region: .bottom, slot: .continuous),
            previous: model.configuration, action: nil, locksProvider: false)
        XCTAssertFalse(model.packageOperationChoices(for: context).contains { $0.package.id == unit.id })
        XCTAssertEqual(memory.writes, 0)
    }
    func testSourceRefreshKeepsOwningPackageSelectedWhenRecipeRevisionChanges() throws {
        let memory = Memory()
        var package = windowPackage()
        package.manifest.id = "org.example.local-controls"
        memory.configuration.sourceEntries = [.init(package: package, acquisition: .externalFile)]
        let model = SettingsFeatureModel(dependencies: memory.dependencies)
        let unit = try XCTUnwrap(model.packageUnits.first { $0.id == package.manifest.id })
        model.selectTemplateLibraryItem(.template(unit.gestures[0].reference))
        package.manifest.version = "5.0.0"

        memory.configuration.sourceEntries = [.init(package: package, acquisition: .externalFile)]
        model.receiveExternalConfiguration(memory.configuration)
        XCTAssertEqual(model.librarySelection, .package(unit.id))
        memory.configuration.sourceEntries = []
        model.receiveExternalConfiguration(memory.configuration)
        XCTAssertNil(model.librarySelection)
        XCTAssertEqual(memory.writes, 0)
    }

    func testPureNavigationReconcilesDeletedProfileWithoutChangingConfiguration() {
        let navigation = SettingsNavigationState()
        var configuration = SpiraConfiguration.withSampleAppDials
        let original = configuration
        navigation.navigate(.profile("safari"), configuration: configuration)
        navigation.navigate(.gesture("top"), configuration: configuration)
        navigation.selectStage(.init(index: 999, negative: false), configuration: configuration)
        XCTAssertEqual(configuration, original)
        XCTAssertEqual(navigation.selectedProfileID, "safari")
        configuration.profiles.removeAll { $0.id == "safari" }
        navigation.reconcile(configuration)
        XCTAssertEqual(navigation.selectedProfileID, AppProfile.defaultID)
        navigation.navigate(.page(.library), configuration: configuration)
        XCTAssertEqual(navigation.section, .library); XCTAssertNil(navigation.gestureSelection)
        XCTAssertNil(navigation.previewStage)
    }
    func testWorkspaceObservationOwnsSubscriptionsAndReleasesThemOnDeparture() {
        var starts = 0, stops = 0
        let transport = TrackpadObservationTransport(available: true, stop: { _ in stops += 1 },
            observe: { _, _ in starts += 1; return UUID() })
        let observation = SettingsObservationModel(dependencies: .init(touchTransport: transport))
        let configuration = SpiraConfiguration.withSampleAppDials
        observation.start(configuration: configuration, profile: configuration.defaultProfile)
        observation.touches.setVisible(true)
        XCTAssertEqual(starts, 1)
        observation.profileChanged(configuration: configuration, profile: configuration.profiles.first { $0.id == "safari" }!)
        XCTAssertEqual(starts, 2); XCTAssertEqual(stops, 1)
        observation.stop(); observation.stop()
        XCTAssertEqual(stops, 2); XCTAssertFalse(observation.touches.isObserving)
    }
    func testRecoveryPublishesOnlyAcknowledgedStorageAndRejectsReentry() async {
        let original = SpiraConfiguration.withSampleAppDials
        var stored = original
        var loadError: String? = "fixture load failure"
        var calls = 0
        var resume: CheckedContinuation<Void, Never>?
        let entered = expectation(description: "recovery entered")
        var dependencies = SettingsDependencies(load: { stored }, configurationAccess: .memory(load: { stored }, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous

            }), loadError: { loadError },
            chooseApplication: { nil })
        dependencies.recoverConfiguration = { _ in
            calls += 1
            await withCheckedContinuation { continuation in resume = continuation; entered.fulfill() }
            stored.profiles[1].isEnabled.toggle(); loadError = nil
        }
        let model = SettingsFeatureModel(dependencies: dependencies)
        let pending = Task { await model.recoverConfiguration(.restore) }
        await fulfillment(of: [entered], timeout: 2)
        XCTAssertTrue(model.isSaving)
        XCTAssertEqual(model.configuration, original)
        XCTAssertNotNil(model.loadError)
        await model.recoverConfiguration(.retry)
        XCTAssertEqual(calls, 1)
        resume?.resume()
        await pending.value
        XCTAssertFalse(model.isSaving)
        XCTAssertEqual(model.configuration, stored)
        XCTAssertNil(model.loadError)
    }

    func testAppPresetPreviewCancelAndAllKeepNeverWrite() async throws {
        let memory = Memory(), preset = windowPreset()
        let model = SettingsFeatureModel(dependencies: presetDependencies(memory))
        model.beginTemplateUse(.kit(preset.id))
        guard case .appPresetUse(let context) = model.presentedSheet else { return XCTFail("Missing App preset flow") }
        let reviewPrepared = await model.reviewAppPreset(context, choices: context.choices)
        let review = try XCTUnwrap(reviewPrepared)
        XCTAssertNotEqual(review.candidate, memory.configuration)
        XCTAssertEqual(model.configuration, memory.configuration); XCTAssertEqual(memory.writes, 0)
        model.dismissSheet()
        XCTAssertFalseValue(await model.confirmAppPreset(review, context: context))
        XCTAssertEqual(memory.writes, 0)
        model.beginTemplateUse(.kit(preset.id))
        guard case .appPresetUse(let keepContext) = model.presentedSheet else { return XCTFail("Missing flow") }
        let keepPrepared = await model.reviewAppPreset(keepContext, choices: .init(edges: [], dial: false, destination: .application("org.example.editor")))
        let keep = try XCTUnwrap(keepPrepared)
        XCTAssertTrueValue(await model.confirmAppPreset(keep, context: keepContext))
        await model.finishAppPreset(keep)
        XCTAssertNil(model.presentedSheet); XCTAssertEqual(memory.writes, 0)
        XCTAssertEqual(model.configuration, memory.configuration)
    }
    func testAppPresetAtomicSaveFailureRetryAndReopen() async throws {
        let memory = Memory()
        // Keep the committed store alive independently of presentation.
        let subject = SettingsFeatureModel(dependencies: presetDependencies(memory))
        subject.beginTemplateUse(.kit(windowPreset().id))
        guard case .appPresetUse(let context) = subject.presentedSheet else { return XCTFail("Missing flow") }
        let reviewPrepared = await subject.reviewAppPreset(context, choices: context.choices)
        let review = try XCTUnwrap(reviewPrepared)
        memory.rejectWrites = true
        XCTAssertFalseValue(await subject.confirmAppPreset(review, context: context))
        XCTAssertEqual(subject.configuration, context.previous); XCTAssertEqual(memory.configuration, context.previous)
        XCTAssertEqual(memory.writes, 0); XCTAssertNotNil(subject.presentedSheet)
        memory.rejectWrites = false
        let retryPrepared = await subject.reviewAppPreset(context, choices: context.choices)
        let retry = try XCTUnwrap(retryPrepared)
        XCTAssertTrueValue(await subject.confirmAppPreset(retry, context: context))
        await subject.finishAppPreset(retry)
        XCTAssertEqual(memory.writes, 1); XCTAssertNil(subject.presentedSheet)
        XCTAssertEqual(SettingsFeatureModel(dependencies: presetDependencies(memory)).configuration, subject.configuration)
        let applied = try XCTUnwrap(subject.configuration.profiles.first { $0.bundleIdentifier == context.choices.destination.bundleIdentifier })
        XCTAssertEqual(applied.gestureBindings.first?.authoredOrigin, review.candidate.profiles.last?.gestureBindings.first?.authoredOrigin)
        XCTAssertEqual(applied.dial?.actionIDs.count, context.definition.dialActions.count)
        XCTAssertFalseValue(await subject.confirmAppPreset(review, context: context))
        XCTAssertEqual(memory.writes, 1)
    }
    func testAppPresetRejectsStaleConfigurationAndChangedOrMissingSource() async throws {
        for stale in 0..<3 {
            let memory = Memory(); var sources = [windowPreset()]
            memory.configuration = try GestureConfigurationCommand.storePackage(presetPackage()).applying(to: memory.configuration)
            var definitions = AppPackageResources.initialGestures + (try GestureSourceAdapter.definitions(from: presetPackage(), locale: "en"))
            var dependencies = memory.dependencies
            dependencies.contentCatalog = { config, locale, _ in try .fixture(configuration: config, locale: locale, gestures: definitions, presets: sources) }
            let model = SettingsFeatureModel(dependencies: dependencies)
            model.beginTemplateUse(.kit(sources[0].id))
            guard case .appPresetUse(let context) = model.presentedSheet else { return XCTFail("Missing flow") }
            let reviewPrepared = await model.reviewAppPreset(context, choices: context.choices)
            let review = try XCTUnwrap(reviewPrepared)
            switch stale {
            case 0: memory.configuration.profiles[0].setDialEnabled(!memory.configuration.profiles[0].isDialEnabled)
            case 1:
                memory.configuration = PackageSourceLifecycle.removing(presetPackage().manifest.id, from: memory.configuration)
            default:
                var updated = presetPackage(); updated.manifest.version = "2.0.0"
                updated.gestures[0].title["en"] = "Updated source"
                memory.configuration = try PackageSourceLifecycle.storing(updated, in: memory.configuration)
            }
            let expected = memory.configuration
            XCTAssertFalseValue(await model.confirmAppPreset(review, context: context))
            XCTAssertEqual(memory.configuration, expected); XCTAssertEqual(memory.writes, 0)
            XCTAssertNotNil(model.message)
        }
    }
    func testActionDeletionUsesSameReferencesAndNeverRemovesDisabledAssignments() async throws {
        let memory = Memory(configuration: .withSampleAppDials)
        memory.configuration.profiles[0].setDialEnabled(false)
        memory.configuration.profiles[1].storeDial(nil)

        memory.configuration.profiles[1].isEnabled = false
        let model = SettingsFeatureModel(dependencies: memory.dependencies)
        let before = model.configuration
        XCTAssertTrue(model.actionReferences("default.finder").contains { $0.profileID == "safari" && $0.origin == .inherited && !$0.isEnabled })
        XCTAssertFalseValue(await model.deleteAction("default.finder"))
        XCTAssertEqual(model.configuration, before); XCTAssertEqual(memory.writes, 0)
        XCTAssertNotNil(model.message)
        XCTAssertFalseValue(await model.deleteAction("missing"))
    }
    func testRemovedPositionsDoNotBecomeAnUnassignedLibrary() async throws {
        let memory = Memory(); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        let id = model.dialConfiguration.actionIDs[0]
        await model.removeDialAction(id, profileID: model.selectedProfileID)
        XCTAssertNil(model.configuration.action(id))
        XCTAssertEqual(SettingsFeatureModel(dependencies: memory.dependencies).configuration, model.configuration)
    }
    func testDetachedActionDeletionDoesNotOfferSnapshotWriteBypass() async throws {
        let memory = Memory()
        let model = SettingsFeatureModel(dependencies: memory.dependencies)
        XCTAssertFalseValue(await model.deleteAction("missing"))
        XCTAssertEqual(memory.writes, 0)
    }

    private func applyApplicationDial(_ model: SettingsFeatureModel, _ apps: [SettingsApplication], profileID: String) async -> Bool {
        await saveDialSetup(model, .applications(apps.map { .init(name: $0.name, bundleIdentifier: $0.bundleIdentifier) }),
                            profileID: profileID)
    }

    private func saveDialSetup(_ model: SettingsFeatureModel, _ mutation: DialConfigurationMutation, profileID: String) async -> Bool {
        switch await model.requestDialSetup(mutation, profileID: profileID, previous: model.configuration) {
        case .saved: return true
        case .review(let setup): return await model.confirmDialSetup(setup)
        case nil: return false
        }
    }

    func testQuickDialSetupReviewsOnlyStoredAppDials() async throws {
        let existing = SpiraAction(name: "Existing", configuration: .openURL("https://example.com"))
        let stored = DialConfiguration(actionIDs: [existing.id], localActions: [existing], hapticEnabled: false)
        let overrides: [ProfileOverride<DialConfiguration>] = [.inherit, .disabled(nil), .custom(.init(actionIDs: [])), .disabled(stored)]
        for override in overrides {
            var before = SpiraConfiguration.demo
            let target = AppProfile(id: "target", bundleIdentifier: "fixture.target", dialOverride: override, isEnabled: true)
            let command = SpiraAction(name: "Raycast", configuration: .raycastCommand("raycast://extensions/fixture/commands/run"))
            before.fixtureAddDialAction(command)
            before.profiles.append(target)

            for mutation in [DialConfigurationMutation.applications([.init(name: "Notes", bundleIdentifier: "fixture.notes")]), .raycast([command.id])] {
                let memory = Memory(configuration: before)
                let model = SettingsFeatureModel(dependencies: memory.dependencies)
                let result = await model.requestDialSetup(mutation, profileID: target.id, previous: before)
                if override.settings != nil {
                    guard case .review(let setup)? = result else { return XCTFail("Expected replacement review") }
                    XCTAssertEqual(setup.review.prepared.previous, before)
                    XCTAssertEqual(memory.configuration, before)
                    XCTAssertEqual(memory.writes, 0)
                    XCTAssertTrueValue(await model.confirmDialSetup(setup))
                    XCTAssertEqual(memory.configuration, setup.review.prepared.candidate)
                } else {
                    guard case .saved? = result else { return XCTFail("Expected direct apply") }
                }
                let saved = try XCTUnwrap(memory.configuration.profiles.last)
                XCTAssertEqual(saved.dial?.actionIDs.count, 1)
                XCTAssertEqual(saved.isDialEnabled, target.isDialEnabled)
                XCTAssertEqual(saved.dial?.hapticEnabled, before.dialConfiguration(for: target).hapticEnabled)
                XCTAssertEqual(memory.configuration.defaultProfile, before.defaultProfile)
                XCTAssertEqual(memory.writes, 1)
            }
        }
    }

    func testDialInheritanceReviewShowsLocalAndGlobalValuesAndDoesNotWriteUntilConfirmed() async throws {
        var before = SpiraConfiguration.demo
        let action = SpiraAction(name: "Local", configuration: .openURL("https://example.com"))
        let target = AppProfile(id: "target", bundleIdentifier: "fixture.target",
            dialOverride: .disabled(.init(actionIDs: [action.id], localActions: [action], hapticEnabled: false)), isEnabled: true)
        before.profiles.append(target)
        let memory = Memory(configuration: before)
        let model = SettingsFeatureModel(dependencies: memory.dependencies)

        let cancelled = await model.requestDialSetup(.restoreInheritance, profileID: target.id, previous: before)
        guard case .review? = cancelled else { return XCTFail("Expected inheritance review") }
        XCTAssertEqual(memory.configuration, before)
        XCTAssertEqual(memory.writes, 0)
        let latest = await model.requestDialSetup(.restoreInheritance, profileID: target.id, previous: before)
        guard case .review(let setup)? = latest else { return XCTFail("Expected a new inheritance review") }
        let candidate = setup.review.prepared.candidate
        let saved = try XCTUnwrap(candidate.profiles.last)
        XCTAssertTrue(setup.isRestoring)
        XCTAssertEqual(before.dialPreview(for: target).configuration.actionIDs, [action.id])
        XCTAssertEqual(candidate.dialConfiguration(for: saved), before.defaultProfile.dial)
        XCTAssertEqual(saved.dialOverride, .disabled(nil))
        XCTAssertTrueValue(await model.confirmDialSetup(setup))
        XCTAssertEqual(memory.configuration, candidate)
        XCTAssertEqual(memory.writes, 1)
    }

    func testQuickDialSetupRejectsStaleApplyAndStaleReplacement() async throws {
        var before = SpiraConfiguration.demo
        let target = AppProfile(id: "target", bundleIdentifier: "fixture.target", isEnabled: true)
        before.profiles.append(target)
        let memory = Memory(configuration: before)
        let model = SettingsFeatureModel(dependencies: memory.dependencies)
        let operation = DialConfigurationMutation.applications([.init(name: "Notes", bundleIdentifier: "fixture.notes")])

        memory.configuration.profiles[1].storeDial(.init(actionIDs: []))
        let staleApply = await model.requestDialSetup(operation, profileID: target.id, previous: before)
        XCTAssertNil(staleApply)
        XCTAssertEqual(model.configuration, memory.configuration)
        let next = await model.requestDialSetup(operation, profileID: target.id, previous: model.configuration)
        guard case .review(let setup)? = next else { return XCTFail("Expected the newly stored Dial to require confirmation") }
        memory.configuration.profiles[1].setDialEnabled(false)
        XCTAssertFalseValue(await model.confirmDialSetup(setup))
        XCTAssertEqual(model.configuration, memory.configuration)
        XCTAssertEqual(memory.writes, 0)
    }

    func testApplicationDialReusesEnabledActionsAndOnlyOverridesChosenProfile() async throws {
        let memory = Memory(configuration: .withSampleAppDials)
        let existing = SpiraAction(name: "My browser", icon: "heart", configuration: .launchApplication(bundleIdentifier: "fixture.browser"))
        let disabled = SpiraAction(name: "Disabled browser", icon: "app", configuration: existing.configuration, isEnabled: false)
        memory.configuration.profiles[1].storeDial(.init(actionIDs: [disabled.id], localActions: [disabled]))
        memory.configuration.profiles[2].storeDial(.init(actionIDs: [existing.id], localActions: [existing]))

        let before = memory.configuration
        let owner = SettingsFeatureModel(dependencies: memory.dependencies)
        let target = try XCTUnwrap(before.profiles.first { !$0.isDefault })
        let apps = [SettingsApplication(name: "Notes", bundleIdentifier: "fixture.notes"),
                    SettingsApplication(name: "Browser", bundleIdentifier: "fixture.browser")]
        XCTAssertTrueValue(await applyApplicationDial(owner, apps, profileID: target.id))
        let changed = try XCTUnwrap(owner.configuration.profiles.first { $0.id == target.id })
        XCTAssertEqual(changed.bundleIdentifier, target.bundleIdentifier)
        XCTAssertEqual(changed.gestureBindings, target.gestureBindings)
        XCTAssertNotEqual(changed.dial?.actionIDs.last, existing.id)
        XCTAssertEqual(changed.dial?.origin, before.dialConfiguration(for: target).origin)
        XCTAssertEqual(owner.configuration.defaultProfile, before.defaultProfile)
        XCTAssertEqual(changed.dial?.actionIDs.last.flatMap(owner.configuration.action)?.configuration, existing.configuration)
        XCTAssertNil(owner.configuration.actions.first { $0.id == disabled.id })
        XCTAssertEqual(memory.writes, 1)
        XCTAssertTrueValue(await applyApplicationDial(owner, apps, profileID: target.id))
        try ConfigurationValidator.validate(owner.configuration)
        XCTAssertEqual(memory.writes, 1)
    }

    func testApplicationDialCreatesAnActionWithoutRepurposingDisabledOrReservedActions() async throws {
        let memory = Memory()
        let disabled = SpiraAction(name: "Target", icon: "heart", configuration: .launchApplication(bundleIdentifier: "fixture.target"), isEnabled: false)
        // Reserved slots currently belong to Raycast; use a valid slot rather than an invalid App slot.
        let reserved = SpiraAction(id: "fixture.slot", name: "Target", icon: "bolt",
            configuration: .raycastCommand("raycast://extensions/fixture/commands/target"),
            templateSlot: .init(id: "fixture.slot", title: "Target", summary: "", provider: "raycast", capability: "oneShot", required: true))
        memory.configuration.profiles[0].fixtureDial { $0.actionIDs += [disabled.id, reserved.id]; $0.localActions += [disabled, reserved] }
        let before = memory.configuration
        let model = SettingsFeatureModel(dependencies: memory.dependencies)
        let app = SettingsApplication(name: "Target", bundleIdentifier: "fixture.target")
        XCTAssertTrueValue(await applyApplicationDial(model, [app], profileID: AppProfile.defaultID))
        let id = try XCTUnwrap(model.configuration.defaultProfile.dial?.actionIDs.first)
        let created = try XCTUnwrap(model.configuration.action(id))
        XCTAssertNotEqual(id, disabled.id); XCTAssertNotEqual(id, reserved.id)
        XCTAssertEqual(created.configuration, .launchApplication(bundleIdentifier: app.bundleIdentifier))
        XCTAssertEqual(created.name, app.name); XCTAssertNil(created.appearance.icon); XCTAssertEqual(created.icon, .systemSymbol("app"))
        XCTAssertTrue(created.isEnabled); XCTAssertNil(created.templateSlot)
        try ConfigurationValidator.validate(model.configuration)
        for action in before.actions where !before.defaultProfile.dial!.actionIDs.contains(action.id) && action.id != disabled.id && action.id != reserved.id {
            XCTAssertEqual(model.configuration.actions.first { $0.id == action.id }, action)
        }
    }

    func testApplicationDialPreservesInheritedAndCustomHapticsAndProfileEnablement() async throws {
        for inherits in [true, false] {
            for enabled in [true, false] {
                let memory = Memory(configuration: .withSampleAppDials)
                let index = try XCTUnwrap(memory.configuration.profiles.firstIndex { !$0.isDefault })
                memory.configuration.profiles[0].fixtureDial { $0.hapticEnabled = false }
                memory.configuration.profiles[0].setDialEnabled(false)
                memory.configuration.profiles[index].storeDial(inherits ? nil : .init(actionIDs: [], hapticEnabled: true))
                memory.configuration.profiles[index].isEnabled = enabled
                memory.configuration.profiles[index].setDialEnabled(!enabled)

                let before = memory.configuration
                let target = before.profiles[index]
                let haptic = before.dialConfiguration(for: target).hapticEnabled
                let model = SettingsFeatureModel(dependencies: memory.dependencies)
                XCTAssertTrueValue(await applyApplicationDial(model, [.init(name: "Target", bundleIdentifier: "fixture.target")], profileID: target.id))
                let changed = try XCTUnwrap(model.configuration.profiles.first { $0.id == target.id })
                XCTAssertEqual(changed.dial?.hapticEnabled, haptic)
                XCTAssertEqual(changed.dial?.origin, before.dialConfiguration(for: target).origin)
                var expected = target; expected.storeDial(changed.dial)
                XCTAssertEqual(changed, expected)
                XCTAssertEqual(model.configuration.profiles.filter { $0.id != target.id }, before.profiles.filter { $0.id != target.id })
            }
        }
    }

    func testApplicationDialKeepsItsExplicitProfileAcrossNavigationDuringSave() async throws {
        let memory = Memory(configuration: .withSampleAppDials)
        let target = AppProfile(id: "fixture.target-profile", bundleIdentifier: "fixture.target", dial: nil, gestureBindings: [], isEnabled: true)
        memory.configuration.profiles.append(target)
        let before = memory.configuration
        var dependencies = memory.dependencies
        let perform = dependencies.configurationAccess.perform
        var acknowledgement: CheckedContinuation<Void, Never>?
        let admitted = expectation(description: "Write admitted")
        dependencies.configurationAccess.perform = { operations, previous, catalog in
            await withCheckedContinuation { acknowledgement = $0; admitted.fulfill() }
            return try await perform(operations, previous, catalog)
        }
        let model = SettingsFeatureModel(dependencies: dependencies)
        let other = try XCTUnwrap(before.profiles.first { !$0.isDefault && $0.id != target.id })
        await model.requestNavigation(.profile(other.id))
        let save = Task { await applyApplicationDial(model, [.init(name: "Target", bundleIdentifier: "fixture.target")], profileID: target.id) }
        await fulfillment(of: [admitted], timeout: 2)
        let pending = try XCTUnwrap(acknowledgement)
        XCTAssertTrue(model.isSaving)
        XCTAssertEqual(model.configuration, before)
        await model.requestNavigation(.profile(AppProfile.defaultID))
        pending.resume()
        XCTAssertTrueValue(await save.value)
        XCTAssertEqual(model.selectedProfileID, AppProfile.defaultID)
        XCTAssertEqual(model.configuration.profiles.filter { $0.id != target.id }, before.profiles.filter { $0.id != target.id })
        let dial = try XCTUnwrap(model.configuration.profiles.first { $0.id == target.id }?.dial)
        XCTAssertEqual(dial.actionIDs.count, 1)
        XCTAssertEqual(model.configuration.action(dial.actionIDs[0])?.configuration, .launchApplication(bundleIdentifier: "fixture.target"))
    }

    func testApplicationDialRejectsInvalidChoicesAndFailedSaveIsAtomic() async {
        let memory = Memory()
        let model = SettingsFeatureModel(dependencies: memory.dependencies)
        let before = model.configuration
        let app = SettingsApplication(name: "App", bundleIdentifier: "fixture.app")
        XCTAssertFalseValue(await applyApplicationDial(model, [], profileID: AppProfile.defaultID))
        XCTAssertFalseValue(await applyApplicationDial(model, [app, app], profileID: AppProfile.defaultID))
        XCTAssertFalseValue(await applyApplicationDial(model, [app], profileID: "missing"))
        let six = (0..<6).map { SettingsApplication(name: "App", bundleIdentifier: "fixture.app.\($0)") }
        XCTAssertFalseValue(await applyApplicationDial(model, six, profileID: AppProfile.defaultID))
        memory.rejectWrites = true
        XCTAssertFalseValue(await applyApplicationDial(model, [app], profileID: AppProfile.defaultID))
        XCTAssertEqual(model.configuration, before); XCTAssertEqual(memory.configuration, before)
    }

    func testDialPreviewFocusIsEphemeralRepeatableAndClearsWhenActionDisappears() async throws {
        let memory = Memory()
        let owner = SettingsFeatureModel(dependencies: memory.dependencies)
        await owner.requestNavigation(.mode(.dial))
        let id = try XCTUnwrap(owner.dialActions.first?.id)
        owner.selectDialAction(id)
        let first = try XCTUnwrap(owner.previewDialActionToken)
        XCTAssertEqual(owner.previewDialActionID, id)
        owner.selectDialAction(id)
        XCTAssertNotEqual(owner.previewDialActionToken, first)
        let repeated = owner.previewDialActionToken
        owner.selectDialAction("missing")
        XCTAssertEqual(owner.previewDialActionToken, repeated)
        owner.selectDialAction(nil)
        XCTAssertNil(owner.previewDialActionID)
        XCTAssertNil(owner.previewDialActionToken)
        owner.selectDialAction(id)
        var next = owner.configuration
        next.profiles[0].fixtureDial { $0.actionIDs.removeAll { $0 == id }; $0 = InteractionOwnership.finish($0) }
        owner.receiveExternalConfiguration(next)
        XCTAssertNil(owner.previewDialActionID)
        XCTAssertNil(owner.previewDialActionToken)
        XCTAssertEqual(memory.writes, 0)
        XCTAssertNil(owner.presentedSheet)
    }

    func testDialPreviewFocusClearsOnNavigationAndIgnoresClicksOutsideDial() async throws {
        let memory = Memory()
        let owner = SettingsFeatureModel(dependencies: memory.dependencies)
        let id = try XCTUnwrap(owner.dialActions.first?.id)
        owner.selectDialAction(id)
        XCTAssertNil(owner.previewDialActionToken)
        await owner.requestNavigation(.mode(.dial))
        owner.selectDialAction(id)
        await owner.requestNavigation(.gesture(owner.gestures.first?.id))
        XCTAssertNil(owner.previewDialActionID)
        XCTAssertNil(owner.previewDialActionToken)
        owner.selectDialAction(id)
        XCTAssertNil(owner.previewDialActionToken)
        XCTAssertEqual(memory.writes, 0)
    }

    func testDialAssignmentReportsAcceptedAndRejectedWritesWithoutPublishingFailure() async throws {
        let memory = Memory()
        let owner = SettingsFeatureModel(dependencies: memory.dependencies)
        let before = owner.dialConfiguration
        let action = try XCTUnwrap(owner.configuration.actions.first {
            $0.capability == .oneShot && !before.actionIDs.contains($0.id)
        })
        memory.rejectWrites = true
        XCTAssertFalseValue(await owner.assignDialAction(action.id, profileID: owner.selectedProfileID))
        XCTAssertEqual(owner.dialConfiguration, before)
        XCTAssertEqual(memory.writes, 0)
        memory.rejectWrites = false
        XCTAssertTrueValue(await owner.assignDialAction(action.id, profileID: owner.selectedProfileID))
        XCTAssertEqual(Array(owner.dialConfiguration.actionIDs.prefix(before.actionIDs.count)), before.actionIDs)
        XCTAssertNotEqual(owner.dialConfiguration.actionIDs.last, action.id)
        XCTAssertEqual(owner.dialActions.last?.configuration, action.configuration)
        XCTAssertTrueValue(await owner.assignDialAction(action.id, profileID: owner.selectedProfileID))
        XCTAssertNotEqual(owner.dialConfiguration.actionIDs.suffix(2).first, owner.dialConfiguration.actionIDs.last)
        XCTAssertFalseValue(await owner.assignDialAction(action.id, profileID: owner.selectedProfileID), "The Dial is now full")
        XCTAssertFalseValue(await owner.assignDialAction("missing", profileID: owner.selectedProfileID))
        XCTAssertEqual(memory.writes, 2)
    }

    func testSuspendedCommitPublishesOnlyAfterAcknowledgementAndRejectsConcurrentSave() async throws {
        let memory = Memory()
        var dependencies = memory.dependencies
        var acknowledgement: CheckedContinuation<Void, Error>?
        let admitted = expectation(description: "Write admitted")
        dependencies.configurationAccess = .memory(load: { memory.configuration }, acceptPrepared: { prepared in
            try await withCheckedThrowingContinuation { acknowledgement = $0; admitted.fulfill() }
            try Task.checkCancellation()
            guard memory.configuration == prepared.previous else { throw ConfigurationStorageError.conflict }
            memory.configuration = prepared.candidate
        })
        let model = SettingsFeatureModel(dependencies: dependencies), initial = model.configuration
        var action = initial.actions[0]; action.name = "Acknowledged"
        let first = Task { await model.updateAction(action) }
        await fulfillment(of: [admitted], timeout: 2)
        XCTAssertTrue(model.isSaving); XCTAssertEqual(model.configuration, initial)
        var second = action; second.name = "Concurrent"
        XCTAssertFalseValue(await model.updateAction(second))
        let accepted = try XCTUnwrap(acknowledgement)
        accepted.resume(); acknowledgement = nil
        XCTAssertTrueValue(await first.value)
        XCTAssertFalse(model.isSaving)
        XCTAssertEqual(model.configuration.actions[0].name, "Acknowledged")
    }
    func testPendingGestureAcknowledgementDistinguishesExternalEchoFromNewerConfiguration() async throws {
        for echo in [true, false] {
            let memory = Memory(configuration: .withSampleAppDials)
            let initial = memory.configuration
            var binding = initial.defaultProfile.gestureBindings[0]; binding.armingSeconds += 0.02
            var reply: CheckedContinuation<Void, Never>?
            let enteredCommit = expectation(description: "Commit reached acknowledgement boundary")
            var dependencies = memory.dependencies
            let write = dependencies.configurationAccess.perform
            dependencies.configurationAccess.perform = { operations, previous, catalog in
                let next = try await write(operations, previous, catalog)
                await withCheckedContinuation { reply = $0; enteredCommit.fulfill() }
                return next
            }
            let model = SettingsFeatureModel(dependencies: dependencies)
            let lifecycle = SettingsSubmissionLifecycle(); lifecycle.enter()
            var navigation = 0
            let task = try XCTUnwrap(lifecycle.submit(apply: {
                await model.updateGesture(binding, profileID: AppProfile.defaultID)
            }, finished: { navigation += 1 }))
            await fulfillment(of: [enteredCommit], timeout: 2)
            var external = memory.configuration
            if !echo { external.profiles[1].isEnabled.toggle() }
            memory.configuration = external
            model.receiveExternalConfiguration(external)
            try XCTUnwrap(reply).resume()
            let accepted = await task.value
            XCTAssertEqual(accepted, echo)
            XCTAssertEqual(model.configuration, external)
            XCTAssertEqual(memory.configuration, external)
            XCTAssertEqual(memory.writes, 1)
            XCTAssertEqual(navigation, echo ? 1 : 0)
            XCTAssertEqual(lifecycle.rejected, !echo)
            XCTAssertEqual(model.message != nil, !echo)
            XCTAssertFalse(model.isSaving)
        }
    }
    func testDeferredEdgeEditKeepsCapturedProfileAndDepartureSuppressesCompletion() async throws {
        let memory = Memory(configuration: .withSampleAppDials), model = SettingsFeatureModel(dependencies: memory.dependencies)
        let original = model.configuration
        let profileID = model.selectedProfileID
        var binding = original.defaultProfile.gestureBindings[0]; binding.armingSeconds += 0.02
        let lifecycle = SettingsSubmissionLifecycle(); lifecycle.enter()
        var reply: CheckedContinuation<Void, Never>?, navigation = 0
        let admitted = expectation(description: "Write admitted")
        let task = try XCTUnwrap(lifecycle.submit(apply: {
            await withCheckedContinuation { reply = $0; admitted.fulfill() }
            return await model.updateGesture(binding, profileID: profileID)
        }, finished: { navigation += 1 }))
        await fulfillment(of: [admitted], timeout: 2)
        lifecycle.leave()
        await model.requestNavigation(.profile("safari"))
        try XCTUnwrap(reply).resume(); _ = await task.value
        XCTAssertEqual(model.selectedProfileID, "safari")
        XCTAssertEqual(model.configuration.profiles[1], original.profiles[1])
        XCTAssertEqual(model.configuration.defaultProfile.gestureBindings[0], binding)
        XCTAssertEqual(model.configuration, memory.configuration)
        XCTAssertEqual(memory.writes, 1); XCTAssertEqual(navigation, 0)
        XCTAssertFalseValue(await model.updateGesture(binding, profileID: "missing"))
        XCTAssertEqual(memory.writes, 1)
    }

    func testCancelledCommitDoesNotPublishOrFinishNavigation() async throws {
        let memory = Memory()
        var dependencies = memory.dependencies
        var acknowledgement: CheckedContinuation<Void, Error>?
        let admitted = expectation(description: "Write admitted")
        dependencies.configurationAccess = .memory(load: { memory.configuration }, acceptPrepared: { _ in
            try await withCheckedThrowingContinuation { acknowledgement = $0; admitted.fulfill() }
            try Task.checkCancellation()
        })
        let model = SettingsFeatureModel(dependencies: dependencies), initial = model.configuration
        var action = initial.actions[0]; action.name = "Cancelled"
        let save = Task { await model.updateAction(action) }
        await fulfillment(of: [admitted], timeout: 2)
        save.cancel()
        acknowledgement?.resume(); acknowledgement = nil
        XCTAssertFalseValue(await save.value)
        XCTAssertFalse(model.isSaving); XCTAssertEqual(model.configuration, initial)
    }
    func testEveryEditorCommitCarriesObservedSnapshotAndRejectsConcurrentChange() async {
        let memory = Memory(configuration: .withSampleAppDials)
        let model = SettingsFeatureModel(dependencies: memory.dependencies)
        let displayed = model.configuration
        var concurrent = displayed; concurrent.profiles[1].isEnabled.toggle()
        memory.configuration = concurrent
        var candidate = displayed.actions[0]; candidate.name = "Concurrent edit"
        XCTAssertFalseValue(await model.updateAction(candidate))
        XCTAssertEqual(model.configuration, displayed)
        XCTAssertEqual(memory.configuration, concurrent)
        XCTAssertEqual(memory.writes, 0)
        XCTAssertNotNil(model.message)
        model.refresh()
        XCTAssertTrueValue(await model.updateAction(candidate))
        XCTAssertEqual(memory.configuration.profiles[1].isEnabled, concurrent.profiles[1].isEnabled)
        XCTAssertEqual(memory.writes, 1)
    }

    func testAddingAppSelectsExistingOrCreatesInheritingProfileWithoutDuplicates() async {
        let memory = Memory(configuration: .withSampleAppDials); var chosen = "com.apple.Safari"
        var dependencies = memory.dependencies
        dependencies.chooseApplication = { .init(name: "Fixture", bundleIdentifier: chosen) }
        let model = SettingsFeatureModel(dependencies: dependencies)
        await model.addApplication()
        XCTAssertEqual(model.selectedProfileID, "safari"); XCTAssertEqual(memory.writes, 0)
        chosen = "org.example.new"
        await model.addApplication()
        let id = model.selectedProfileID
        XCTAssertEqual(model.profile.bundleIdentifier, chosen)
        XCTAssertTrueValue(model.profile.gestureBindings.isEmpty); XCTAssertTrueValue(model.profile.disabledGestureRegions.isEmpty)
        XCTAssertNil(model.profile.dial); XCTAssertEqual(model.gestures, model.configuration.defaultProfile.gestureBindings)
        await model.addApplication()
        XCTAssertEqual(model.selectedProfileID, id); XCTAssertEqual(memory.writes, 1)
    }
    func testAppGestureModesPersistAtomicallyAndRestoreInheritance() async throws {
        let memory = Memory(configuration: .withSampleAppDials); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.profile("safari")); await model.requestNavigation(.gesture("top"))
        let original = try XCTUnwrap(model.selectedGesture)
        XCTAssertEqual(model.profile.gestureMode(for: .top), .inherit)
        XCTAssertTrueValue(await model.setGestureMode(.custom, for: .top, profileID: model.selectedProfileID))
        XCTAssertEqual(model.profile.gestureMode(for: .top), .custom)
        var custom = try XCTUnwrap(model.selectedGesture); custom.armingSeconds += 0.02
        XCTAssertTrueValue(await model.updateGesture(custom, profileID: model.selectedProfileID))
        XCTAssertEqual(model.profile.bundleIdentifier, "com.apple.Safari")
        memory.rejectWrites = true
        XCTAssertFalseValue(await model.setGestureMode(.disabled, for: .top, profileID: model.selectedProfileID))
        XCTAssertEqual(model.selectedGesture, custom)
        memory.rejectWrites = false
        XCTAssertTrueValue(await model.setGestureMode(.disabled, for: .top, profileID: model.selectedProfileID))
        XCTAssertEqual(model.profile.gestureMode(for: .top), .disabled)
        XCTAssertFalseValue(try XCTUnwrap(model.selectedGesture).isEnabled)
        XCTAssertEqual(model.profile.gestureBindings.first?.armingSeconds, custom.armingSeconds)
        XCTAssertTrueValue(await model.setGestureMode(.custom, for: .top, profileID: model.selectedProfileID))
        XCTAssertEqual(model.selectedGesture, custom)
        XCTAssertTrueValue(await model.setGestureMode(.disabled, for: .top, profileID: model.selectedProfileID))
        XCTAssertTrueValue(await model.setGestureMode(.inherit, for: .top, profileID: model.selectedProfileID))
        XCTAssertEqual(model.profile.gestureMode(for: .top), .inherit)
        XCTAssertEqual(model.selectedGesture, original)
        XCTAssertTrueValue(model.profile.disabledGestureRegions.isEmpty)
    }
    func testCustomCanEnableGloballyDisabledGestureAndInheritanceKeepsGlobalDisabled() async throws {
        let memory = Memory(configuration: .withSampleAppDials); memory.configuration.profiles[0].fixtureGesture(0) { $0.isEnabled = false }
        let model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.profile("safari")); await model.requestNavigation(.gesture("top"))
        XCTAssertFalseValue(try XCTUnwrap(model.selectedGesture).isEnabled)
        XCTAssertTrueValue(await model.setGestureMode(.custom, for: .top, profileID: model.selectedProfileID))
        XCTAssertTrueValue(try XCTUnwrap(model.selectedGesture).isEnabled)
        XCTAssertTrueValue(await model.setGestureMode(.inherit, for: .top, profileID: model.selectedProfileID))
        XCTAssertFalseValue(try XCTUnwrap(model.selectedGesture).isEnabled)
        await model.requestNavigation(.profile(AppProfile.defaultID))
        XCTAssertFalseValue(await model.setGestureMode(.inherit, for: .top, profileID: model.selectedProfileID))
    }
    func testGestureEditTransactionKeepsPageAndCommittedValuesOnFailureThenCompletesOnRetry() async throws {
        let memory = Memory(); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.gesture("top"))
        let original = try XCTUnwrap(model.selectedGesture)
        var candidate = original; candidate.armingSeconds += 0.02
        let editor = SettingsSubmissionLifecycle(); editor.enter()
        var navigations = 0
        memory.rejectWrites = true
        XCTAssertFalseValue(await editor.apply({ await model.updateGesture(candidate, profileID: model.selectedProfileID) }, finished: { navigations += 1 }))
        XCTAssertEqual(editor.failure, .persistence)
        XCTAssertEqual(model.selectedGesture, original)
        XCTAssertEqual(navigations, 0)
        XCTAssertEqual(memory.writes, 0)
        memory.rejectWrites = false
        XCTAssertTrueValue(await editor.apply({ await model.updateGesture(candidate, profileID: model.selectedProfileID) }, finished: { navigations += 1 }))
        XCTAssertNil(editor.failure)
        XCTAssertEqual(model.selectedGesture, candidate)
        XCTAssertEqual(navigations, 1)
        XCTAssertEqual(memory.writes, 1)
    }

    func testInvalidGestureParametersAreRejectedBeforeAnyPersistence() async throws {
        let memory = Memory(); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.gesture("bottom"))
        let original = try XCTUnwrap(model.selectedGesture)
        let editor = SettingsSubmissionLifecycle(); editor.enter()
        do {
            let invalid = try GestureParameterMutation.applying(.init(values: [.speed: .number(-1)]), to: original)
            _ = await editor.apply({ await model.updateGesture(invalid, profileID: model.selectedProfileID) })
            XCTFail("Invalid speed must not reach persistence")
        } catch { editor.rejectValidation() }
        XCTAssertEqual(editor.failure, .validation)
        XCTAssertEqual(model.selectedGesture, original)
        XCTAssertEqual(memory.writes, 0)
    }

    func testTemplateApplicationReportsPersistenceFailureWithoutPublishingCandidate() async throws {
        let memory = Memory(); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.gesture("top"))
        let binding = try XCTUnwrap(model.selectedGesture)
        let reference = try XCTUnwrap(AppPackageResources.initialGestures.first { $0.reference.gestureID == "quarters" }).reference
        let before = model.configuration
        memory.rejectWrites = true
        XCTAssertFalseValue(await model.applyGesture(reference, to: binding, profileID: model.selectedProfileID))
        XCTAssertEqual(model.configuration, before)
        XCTAssertEqual(memory.writes, 0)
        XCTAssertNotNil(model.message)
        memory.rejectWrites = false
        XCTAssertTrueValue(await model.applyGesture(reference, to: binding, profileID: model.selectedProfileID))
        XCTAssertEqual(model.selectedGesture?.authoredOrigin, reference.origin)
        XCTAssertEqual(memory.writes, 1)
    }

    func testActionEditingPreservesActivationAndDialAssignmentsWithoutOptIn() async throws {
        let memory = Memory(); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        let before = model.dialConfiguration
        var assigned = try XCTUnwrap(model.configuration.action("default.screenshot"))
        assigned.name = "My browser"; assigned.configuration = .openURL("https://example.com")
        XCTAssertTrueValue(await model.updateAction(assigned))
        XCTAssertEqual(model.dialConfiguration.definition, before.definition)
        XCTAssertTrueValue(model.configuration.action(assigned.id)!.isEnabled)
        var unassigned = try XCTUnwrap(model.configuration.defaultProfile.gestureBindings.first?.localActions.first)
        unassigned.name = "New page"
        XCTAssertTrueValue(await model.updateAction(unassigned))
        XCTAssertEqual(model.dialConfiguration.definition, before.definition)
        await model.assignDialAction(unassigned.id, profileID: model.selectedProfileID)
        XCTAssertNotEqual(model.dialConfiguration.actionIDs.last, unassigned.id)
        XCTAssertEqual(model.dialActions.last?.configuration, unassigned.configuration)
    }
    func testChangingSharedDialActionToScalarRemovesOnlyIncompatibleSlots() async throws {
        let memory = Memory(); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        let before = model.configuration.profiles
        var action = try XCTUnwrap(model.configuration.action("default.screenshot"))
        action.configuration = .volume
        XCTAssertTrueValue(await model.updateAction(action))
        for (original, updated) in zip(before, model.configuration.profiles) {
            XCTAssertEqual(updated.dial?.actionIDs, original.dial?.actionIDs.filter { $0 != action.id })
        }
        XCTAssertNil(model.configuration.action(action.id), "An incompatible removed Dial setting has no remaining owner")
    }

    func testCustomConversionReportsRejectedSaveAndIsAppliedOnlyOnce() async throws {
        let memory = Memory(); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.gesture("top"))
        let original = try XCTUnwrap(model.selectedGesture)
        let before = model.configuration
        memory.rejectWrites = true
        XCTAssertFalseValue(await model.convertToCustom(original, profileID: model.selectedProfileID))
        XCTAssertEqual(model.configuration, before)
        memory.rejectWrites = false
        XCTAssertTrueValue(await model.convertToCustom(original, profileID: model.selectedProfileID))
        let saved = model.configuration
        let writes = memory.writes
        XCTAssertFalseValue(await model.convertToCustom(try XCTUnwrap(model.selectedGesture), profileID: model.selectedProfileID))
        XCTAssertEqual(model.configuration, saved)
        XCTAssertEqual(memory.writes, writes)
    }

    func testFullCatalogFixtureDerivesRecipesFromPackagesAndHasNoPackageTransport() async throws {
        let memory = Memory()
        let catalog = try memory.dependencies.contentCatalog(memory.configuration, "en", "27.1.0")
        XCTAssertEqual(catalog.gestures, catalog.packages.flatMap(\.gestures))
        XCTAssertEqual(Set(catalog.gestures.map(\.reference)), Set(AppPackageResources.initialGestures.map(\.reference)))
        XCTAssertEqual(memory.dependencies.load(), SpiraConfiguration.demo)
    }

    func testApplicationHeaderActionsPersistAndRemovalReturnsToDefault() async {
        let memory = Memory(configuration: .withSampleAppDials)
        let model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.profile("safari"))
        await model.setProfileEnabled(false, profileID: model.selectedProfileID)
        let reopened = SettingsFeatureModel(dependencies: memory.dependencies)
        await reopened.requestNavigation(.profile("safari"))
        XCTAssertFalseValue(reopened.profile.isEnabled)
        await model.removeApplication(model.selectedProfileID)
        XCTAssertEqual(model.selectedProfileID, AppProfile.defaultID)
        XCTAssertFalseValue(memory.configuration.profiles.contains { $0.id == "safari" })
        let writes = memory.writes
        await model.removeApplication(model.selectedProfileID)
        XCTAssertEqual(memory.writes, writes)
    }

    func testTargetedAppEnableAndRemovalDoNotNavigate() async {
        let memory = Memory(configuration: .withSampleAppDials); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.gesture("top"))
        await model.setProfileEnabled(false, profileID: "safari")
        XCTAssertFalseValue(model.configuration.profiles.first { $0.id == "safari" }!.isEnabled)
        XCTAssertEqual(model.selectedProfileID, AppProfile.defaultID)
        XCTAssertEqual(model.selectedGesture?.startRegion, .top)
        XCTAssertTrueValue(model.showsGestureInspector)
        await model.removeApplication("safari")
        XCTAssertEqual(model.selectedProfileID, AppProfile.defaultID)
        XCTAssertTrueValue(model.showsGestureInspector)
        XCTAssertEqual(memory.writes, 2)
    }
    func testTargetedAppMutationFailureKeepsConfigurationAndSelection() async {
        let memory = Memory(configuration: .withSampleAppDials); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        memory.rejectWrites = true
        await model.setProfileEnabled(false, profileID: "safari")
        XCTAssertTrueValue(model.configuration.profiles.first { $0.id == "safari" }!.isEnabled)
        XCTAssertEqual(model.selectedProfileID, AppProfile.defaultID)
        XCTAssertNotNil(model.message)
        memory.rejectWrites = false
        await model.setProfileEnabled(false, profileID: "safari")
        XCTAssertNil(model.message)
    }

    func testGestureInspectorRetainsSelectionAcrossProfilesAndClearsForPages() async {
        let memory = Memory(configuration: .withSampleAppDials)
        let model = SettingsFeatureModel(dependencies: memory.dependencies)
        XCTAssertFalseValue(model.showsGestureInspector)
        await model.requestNavigation(.gesture("top"))
        XCTAssertTrueValue(model.showsGestureInspector)
        await model.requestNavigation(.profile("safari"))
        XCTAssertTrueValue(model.showsGestureInspector)
        XCTAssertEqual(model.selectedGesture?.startRegion, .top)
        await model.requestNavigation(.mode(.dial))
        XCTAssertTrueValue(model.showsGestureInspector)
        await model.requestNavigation(.page(.settings))
        await model.requestNavigation(.page(.gestures))
        XCTAssertFalseValue(model.showsGestureInspector)
        await model.requestNavigation(.gesture("left"))
        XCTAssertTrueValue(model.showsGestureInspector)
        await model.requestNavigation(.gesture(nil))
        XCTAssertFalseValue(model.showsGestureInspector)
        await model.requestNavigation(.gesture("missing"))
        XCTAssertFalseValue(model.showsGestureInspector)
        XCTAssertEqual(memory.writes, 0)
    }

    func testPageNavigationClearsEditingSelectionWithoutPersistingConfiguration() async {
        let memory = Memory()
        let feature = SettingsFeatureModel(dependencies: memory.dependencies)
        await feature.requestNavigation(.mode(.dial))
        await feature.requestNavigation(.page(.settings))
        await feature.requestNavigation(.gesture("left"))
        XCTAssertEqual(feature.section, .settings)
        await feature.requestNavigation(.page(.gestures))
        XCTAssertEqual(feature.section, .gestures)
        XCTAssertEqual(memory.writes, 0)
    }
    func testRegionSelectionResolvesDifferentOverrideIDsAndPreservesStage() async {
        let memory = Memory(configuration: .withSampleAppDials)
        let leftIndex = memory.configuration.profiles[0].gestureBindings.firstIndex { $0.startRegion == .left }!
        memory.configuration.profiles[0].fixtureGesture(leftIndex) { binding in binding.configureCustomFixture(mode: .discrete) }
        memory.configuration.profiles[0].fixtureGesture(leftIndex) { binding in binding.configureCustomFixture(stageCount: 3) }
        var appBinding = memory.configuration.defaultProfile.gestureBindings.first { $0.startRegion == .left }!
        appBinding.id = "safari-left"
        appBinding.configureCustomFixture(stageCount: 2)
        memory.configuration.profiles[1].fixtureGestures([appBinding])
        let model = SettingsFeatureModel(dependencies: memory.dependencies)
        XCTAssertNil(model.gestureSelection)
        XCTAssertNil(model.selectedGesture)
        await model.requestNavigation(.gesture("left"))
        model.selectStage(.init(index: 2, negative: false))
        await model.requestNavigation(.profile("safari"))
        XCTAssertEqual(model.gestureSelection, .edge(.left))
        XCTAssertEqual(model.selectedGestureID, "safari-left")
        XCTAssertTrueValue(model.showsGestureInspector)
        XCTAssertEqual(model.previewStage, .init(index: 1, negative: false))
        await model.requestNavigation(.profile(AppProfile.defaultID))
        XCTAssertEqual(model.selectedGestureID, "left")
        XCTAssertEqual(model.previewStage, .init(index: 1, negative: false))
        await model.requestNavigation(.gesture(nil))
        model.refresh()
        XCTAssertNil(model.gestureSelection)
        XCTAssertFalseValue(model.showsGestureInspector)
        XCTAssertEqual(memory.writes, 0)
    }
    func testExternalRefreshAndProfileRemovalResolveSameRegion() async {
        let memory = Memory(configuration: .withSampleAppDials); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.gesture("left"))
        await model.requestNavigation(.profile("safari"))
        var next = model.configuration
        var left = next.defaultProfile.gestureBindings.first { $0.startRegion == .left }!
        left.id = "updated-left"
        next.profiles[0].edges.removeValue(forKey: .left)
        next.profiles[0].storeGesture(left)
        model.receiveExternalConfiguration(next)
        XCTAssertEqual(model.selectedGestureID, "updated-left")
        next.profiles.removeAll { $0.id == "safari" }
        model.receiveExternalConfiguration(next)
        XCTAssertEqual(model.selectedProfileID, AppProfile.defaultID)
        XCTAssertTrueValue(model.showsGestureInspector)
        XCTAssertEqual(model.selectedGestureID, "updated-left")
        next.profiles[0].edges.removeValue(forKey: .left)
        model.receiveExternalConfiguration(next)
        XCTAssertNil(model.gestureSelection)
    }
    func testDialSelectionSurvivesAppSwitchAndWindowStageClamps() async {
        let memory = Memory(configuration: .withSampleAppDials); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.mode(.dial))
        await model.requestNavigation(.profile("safari"))
        XCTAssertEqual(model.gestureSelection, .dial)
        XCTAssertTrueValue(model.showsGestureInspector)
        await model.requestNavigation(.gesture("bottom"))
        model.selectStage(.init(index: 4, negative: false))
        XCTAssertEqual(model.previewStage, .init(index: 2, negative: false))
    }
    func testFixedSlotsCannotBeAddedMovedOrRemovedFromDefault() async {
        let memory = Memory(); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.mode(.dial))
        await model.requestNavigation(.gesture("left"))
        XCTAssertEqual(model.section, .gestures)
        XCTAssertEqual(model.selectedGestureID, "left")
        var extra = model.selectedGesture!
        extra.id = "extra"
        XCTAssertFalseValue(await model.updateGesture(extra, profileID: model.selectedProfileID))
        var moved = model.selectedGesture!
        moved.startRegion = .right
        XCTAssertFalseValue(await model.updateGesture(moved, profileID: model.selectedProfileID))
        XCTAssertFalseValue(await model.setGestureMode(.inherit, for: .left, profileID: model.selectedProfileID))
        XCTAssertEqual(model.gestures.map(\.id), ["top", "left", "right", "bottom"])
        XCTAssertEqual(memory.writes, 0)
    }

    func testDisabledOverrideKeepsItsSlotAndRestoreReusesGlobalValue() async {
        let memory = Memory(configuration: .withSampleAppDials); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.profile("safari"))
        await model.requestNavigation(.gesture("top"))
        var top = model.selectedGesture!
        top.isEnabled = false
        XCTAssertTrueValue(await model.updateGesture(top, profileID: model.selectedProfileID))
        XCTAssertEqual(model.gestures.count, 4)
        XCTAssertFalseValue(model.gestures[0].isEnabled)
        XCTAssertFalseValue(model.configuration.resolvedGestures(for: "com.apple.Safari").contains { $0.binding.id == "top" })
        XCTAssertTrueValue(await model.setGestureMode(.inherit, for: .top, profileID: model.selectedProfileID))
        XCTAssertTrueValue(model.gestures[0].isEnabled)
        XCTAssertTrueValue(model.inherited(model.gestures[0]))
    }

    func testEditPersistsImmediatelyAndNavigationNeverPrompts() async {
        let memory = Memory(); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.gesture("top"))
        var binding = model.selectedGesture!; binding.hapticEnabled = false
        XCTAssertTrueValue(await model.updateGesture(binding, profileID: model.selectedProfileID), model.message ?? "")
        XCTAssertEqual(memory.configuration.defaultProfile.gestureBindings.first?.hapticEnabled, false)
        await model.requestNavigation(.page(.library))
        XCTAssertEqual(model.section, .library)
        XCTAssertEqual(SettingsFeatureModel(dependencies: memory.dependencies).gestures.first?.hapticEnabled, false)
    }
    func testViewingInheritedGestureDoesNotWriteButEditingCreatesOverride() async {
        let memory = Memory(configuration: .withSampleAppDials); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.profile("safari"))
        await model.requestNavigation(.gesture("top"))
        var binding = model.selectedGesture!
        XCTAssertTrueValue(model.inherited(binding))
        XCTAssertTrueValue(await model.updateGesture(binding, profileID: model.selectedProfileID), model.message ?? ""); XCTAssertEqual(memory.writes, 0)
        binding.hapticEnabled = false
        XCTAssertTrueValue(await model.updateGesture(binding, profileID: model.selectedProfileID), model.message ?? ""); XCTAssertFalseValue(model.inherited(binding))
        XCTAssertTrueValue(await model.setGestureMode(.inherit, for: binding.startRegion, profileID: model.selectedProfileID))
        XCTAssertEqual(model.selectedGestureID, binding.id); XCTAssertTrueValue(model.inherited(model.selectedGesture!))
    }
    func testWriteFailurePreservesAppliedConfigurationAndAllowsCorrection() async {
        let memory = Memory(); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        let before = model.configuration
        memory.rejectWrites = true
        await model.requestNavigation(.gesture("top"))
        var binding = model.selectedGesture!; binding.hapticEnabled = false
        XCTAssertFalseValue(await model.updateGesture(binding, profileID: model.selectedProfileID)); XCTAssertEqual(model.configuration, before)
        XCTAssertNotNil(model.message)
        await model.requestNavigation(.page(.library)); XCTAssertEqual(model.section, .library)
        memory.rejectWrites = false
        XCTAssertTrueValue(await model.updateGesture(binding, profileID: model.selectedProfileID), model.message ?? ""); XCTAssertNil(model.message)
    }
    func testExternalChangesApplyWhileActionEditorIsOpen() async {
        let memory = Memory(); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        model.addAction(profileID: model.selectedProfileID)
        var next = memory.configuration; next.profiles[0].setDialEnabled(false)
        memory.configuration = next; model.receiveExternalConfiguration(next)
        XCTAssertFalseValue(model.profile.isDialEnabled); XCTAssertNotNil(model.presentedSheet)
    }
    func testOwnStoreNotificationDoesNotRepublishConfiguration() async {
        let memory = Memory(configuration: .withSampleAppDials); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.setProfileEnabled(false, profileID: "safari")
        let publications = OSAllocatedUnfairLock(initialState: 0)
        withObservationTracking {
            _ = model.configuration
            _ = model.selectedProfileID
            _ = model.selectedGestureID
            _ = model.presentedSheet
        } onChange: {
            publications.withLock { $0 += 1 }
        }
        model.receiveExternalConfiguration(memory.configuration)
        XCTAssertEqual(publications.withLock { $0 }, 0)
    }
    func testObservationTracksComputedProfileWithoutObservingNavigation() async {
        let memory = Memory(); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        let changes = OSAllocatedUnfairLock(initialState: 0)
        withObservationTracking {
            _ = model.profile.isDialEnabled
        } onChange: {
            changes.withLock { $0 += 1 }
        }
        await model.requestNavigation(.page(.library))
        XCTAssertEqual(changes.withLock { $0 }, 0)
        await model.setDialEnabled(false, profileID: model.selectedProfileID)
        XCTAssertEqual(changes.withLock { $0 }, 1)
        XCTAssertFalseValue(model.profile.isDialEnabled)
    }


    func testNewActionRemainsDraftAndIncompleteValuesNeverReachStorage() async throws {
        let memory = Memory(); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        let before = model.configuration
        model.addAction(profileID: model.selectedProfileID)
        guard case .composition(let context) = model.presentedSheet else { return XCTFail("Expected local composer") }
        let incomplete = SpiraAction(name: "", icon: "", configuration: .openURL("https:"))
        XCTAssertFalseValue(await model.saveComposition(incomplete, context: context))
        XCTAssertEqual(model.configuration, before); XCTAssertEqual(memory.writes, 0)
        model.dismissSheet()
        XCTAssertEqual(SettingsFeatureModel(dependencies: memory.dependencies).configuration, before)
    }

    func testAddedWindowZonesCanConvertToUnassignedContinuous() async {
        let memory = Memory(); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.gesture("top"))
        XCTAssertTrueValue(await model.convertToCustom(model.selectedGesture!, profileID: model.selectedProfileID))
        var binding = model.selectedGesture!; binding.configureCustomFixture(stageCount: 3)
        binding.configureCustomFixture {
            if case .staged(var stages) = $0.operation {
                stages[2].positiveActionID = ""
                $0.operation = .staged(stages)
            }
        }
        XCTAssertTrueValue(await model.updateGesture(binding, profileID: model.selectedProfileID), model.message ?? "")
        binding = model.selectedGesture!
        binding.configureCustomFixture(mode: .continuous)
        XCTAssertTrueValue(await model.updateGesture(binding, profileID: model.selectedProfileID), model.message ?? "")
        XCTAssertEqual(model.selectedGesture?.mode, .continuous)
    }
    func testDialCandidateEditsOnlyPublishAfterAcknowledgedSave() async throws {
        for rejects in [true, false] {
            for operation in 0..<3 {
                let memory = Memory(configuration: .withSampleAppDials)
                memory.configuration.profiles[1].storeDial(nil)

                let model = SettingsFeatureModel(dependencies: memory.dependencies)
                await model.requestNavigation(.profile("safari"))
                memory.rejectWrites = rejects
                let before = model.configuration
                let ids = model.dialConfiguration.actionIDs
                XCTAssertGreaterThan(ids.count, 1)
                switch operation {
                case 0: await model.moveDialAction(from: [0], to: ids.count, profileID: model.selectedProfileID)
                case 1: await model.removeDialAction(ids[0], profileID: model.selectedProfileID)
                default: await model.setDialHapticEnabled(!model.dialConfiguration.hapticEnabled, profileID: model.selectedProfileID)
                }
                XCTAssertEqual(model.configuration, memory.configuration)
                XCTAssertEqual(memory.writes, rejects ? 0 : 1)
                XCTAssertEqual(model.configuration == before, rejects)
                XCTAssertEqual(model.message != nil, rejects)
                XCTAssertEqual(model.configuration.defaultProfile, before.defaultProfile)
                XCTAssertEqual(model.profile.edges, before.profiles[1].edges)
                if !rejects {
                    XCTAssertNotNil(model.profile.dial)
                    switch operation {
                    case 0: XCTAssertEqual(model.dialActions.map(\.configuration), (Array(ids.dropFirst()) + [ids[0]]).compactMap { before.action($0)?.configuration })
                    case 1: XCTAssertEqual(model.dialActions.map(\.configuration), ids.dropFirst().compactMap { before.action($0)?.configuration })
                    default: XCTAssertNotEqual(model.dialConfiguration.hapticEnabled, before.dialConfiguration(for: before.profiles[1]).hapticEnabled)
                    }
                }
            }
        }
    }

    func testDialEditCreatesOverrideAndRestoreReturnsToInheritance() async {
        let memory = Memory(configuration: .withSampleAppDials); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.profile("safari"))
        XCTAssertTrueValue(await saveDialSetup(model, .restoreInheritance, profileID: model.selectedProfileID))
        XCTAssertNil(model.profile.dial)
        let id = model.dialConfiguration.actionIDs[0]
        await model.removeDialAction(id, profileID: model.selectedProfileID); XCTAssertNotNil(model.profile.dial)
        XCTAssertFalseValue(model.dialConfiguration.actionIDs.contains(id))
        XCTAssertTrueValue(await saveDialSetup(model, .restoreInheritance, profileID: model.selectedProfileID))
        XCTAssertNil(model.profile.dial)
    }
    func testPresetPreservesConflictingSharedAction() async {
        let memory = Memory()
        let index = memory.configuration.actions.firstIndex { $0.id == "window.leftThird" }!
        memory.configuration.fixtureAction(index) { $0.configuration = .openURL("https://example.com") }
        let model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.gesture("top"))
        await model.applyGesture(AppPackageResources.initialGestures.first { $0.reference.gestureID == "split" }!.reference, to: model.selectedGesture!, profileID: model.selectedProfileID)
        XCTAssertFalse(model.configuration.actions.contains { $0.configuration == .openURL("https://example.com") })
        XCTAssertNotEqual(model.selectedGesture?.negativeActionIDs[0], "window.leftThird")
    }
    func testCreatingRaycastActionDoesNotApplyOrOverwriteTheDial() async throws {
        let memory = Memory(); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        let before = model.configuration
        model.addRaycastAction(profileID: model.selectedProfileID)
        guard case .composition(let context) = model.presentedSheet else { return XCTFail("Expected local composer") }
        XCTAssertEqual(context.seed?.type, .raycastCommand)
        XCTAssertEqual(context.seed?.isConfigured, false)
        XCTAssertEqual(model.configuration, before); XCTAssertEqual(memory.writes, 0)
    }

    func testRaycastQuickConfigurationOnlyAppliesExplicitEligibleActionsToItsProfile() async throws {
        let memory = Memory(configuration: .withSampleAppDials)
        let first = SpiraAction(name: "First", icon: "bolt", configuration: .raycastCommand("raycast://extensions/fixture/commands/first"))
        let second = SpiraAction(name: "Second", icon: "star", configuration: .raycastCommand("raycast://extensions/fixture/commands/second"))
        var disabled = first; disabled.id = "disabled"; disabled.isEnabled = false
        let incomplete = SpiraAction(name: "Pending", icon: "bolt", configuration: .raycastCommand(""))
        let index = try XCTUnwrap(memory.configuration.profiles.firstIndex { !$0.isDefault })
        memory.configuration.profiles[index].setDialEnabled(false)
        memory.configuration.profiles[index].storeDial(nil)
        memory.configuration.profiles.append(.init(id: "raycast-source", bundleIdentifier: "fixture.library", dial: .init(actionIDs: [first.id, second.id, disabled.id, incomplete.id], localActions: [first, second, disabled, incomplete]), gestureBindings: [], isEnabled: true))

        memory.configuration.profiles[0].fixtureDial { $0.hapticEnabled = false }
        let before = memory.configuration, target = before.profiles[index]
        let model = SettingsFeatureModel(dependencies: memory.dependencies)
        for ids in [[], [first.id, first.id], [disabled.id], [incomplete.id], ["missing"], [before.actions[0].id]] {
            XCTAssertFalseValue(await saveDialSetup(model, .raycast(ids), profileID: target.id))
        }
        XCTAssertFalseValue(await saveDialSetup(model, .raycast([first.id]), profileID: "missing"))
        XCTAssertEqual(memory.writes, 0)
        XCTAssertTrueValue(await saveDialSetup(model, .raycast([second.id, first.id]), profileID: target.id))
        let changed = model.configuration.profiles[index]
        XCTAssertEqual(changed.edges, target.edges)
        XCTAssertEqual(changed.isDialEnabled, target.isDialEnabled)
        XCTAssertEqual(changed.dial?.hapticEnabled, false)
        XCTAssertEqual(changed.dial?.actionIDs.compactMap { model.configuration.action($0)?.configuration }, [second.configuration, first.configuration])
        XCTAssertTrue(Set(changed.dial?.actionIDs ?? []).isDisjoint(with: [first.id, second.id]))
        XCTAssertEqual(model.configuration.profiles.last, before.profiles.last)
        XCTAssertEqual(model.configuration.defaultProfile, before.defaultProfile)
        try ConfigurationValidator.validate(model.configuration)
        XCTAssertNil(model.presentedSheet)
        XCTAssertTrueValue(await saveDialSetup(model, .raycast([second.id, first.id]), profileID: target.id))
        XCTAssertEqual(memory.writes, 1)
    }
    func testRaycastQuickConfigurationFailedSaveLeavesTheOriginalDial() async {
        let memory = Memory()
        let action = SpiraAction(name: "Command", icon: "bolt", configuration: .raycastCommand("raycast://extensions/fixture/commands/run"))
        memory.configuration.fixtureAddDialAction(action)
        memory.rejectWrites = true
        let model = SettingsFeatureModel(dependencies: memory.dependencies), before = model.configuration
        XCTAssertFalseValue(await saveDialSetup(model, .raycast([action.id]), profileID: AppProfile.defaultID))
        XCTAssertEqual(model.configuration, before); XCTAssertEqual(memory.configuration, before)
    }

    func testActiveGestureKeepsContactSnapshotAndNextGestureUsesEdit() async {
        let memory = Memory(); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        let recognizer = TrackGestureSession()
        func frame(_ x: Double, _ time: Double, state: Int32 = 4) -> TouchFrame {
            TouchFrame(deviceID: 1, time: time, fingers: [Finger(id: 1, x: x, y: 0.995, state: state)])
        }
        _ = recognizer.process(frame(0.5, 0), candidates: model.configuration.resolvedGestures(for: nil))
        _ = recognizer.process(frame(0.65, 0.01))
        await model.requestNavigation(.gesture("top"))
        XCTAssertTrueValue(await model.convertToCustom(model.selectedGesture!, profileID: model.selectedProfileID))
        var binding = model.selectedGesture!
        let half = binding.positiveActionIDs[1]
        binding.configureCustomFixture {
            if case .staged(var stages) = $0.operation {
                stages[0].positiveActionID = half
                $0.operation = .staged(stages)
            }
        }
        XCTAssertTrueValue(await model.updateGesture(binding, profileID: model.selectedProfileID), model.message ?? "")
        guard case .finished(let original, _)? = recognizer.process(frame(0.65, 0.02, state: 5)) else {
            return XCTFail("Expected contact to finish")
        }
        XCTAssertEqual(original?.id, "window.rightTwoThirds")
        recognizer.reset()
        _ = recognizer.process(frame(0.5, 1), candidates: model.configuration.resolvedGestures(for: nil))
        _ = recognizer.process(frame(0.65, 1.01))
        guard case .finished(let changed, _)? = recognizer.process(frame(0.65, 1.02, state: 5)) else {
            return XCTFail("Expected next contact to finish")
        }
        XCTAssertEqual(changed?.configuration, .windowCommand(.rightHalf))
    }

}

extension SettingsFeatureModelTests {
    func testRepeatedZoneClickIssuesNewFeedbackWithoutPersisting() async throws {
        let memory = Memory()
        let feature = SettingsFeatureModel(dependencies: memory.dependencies)
        XCTAssertNil(feature.previewStageToken)
        await feature.requestNavigation(.gesture("top"))
        feature.selectStage(.init(index: 1, negative: false))
        let first = try XCTUnwrap(feature.previewStageToken)
        feature.selectStage(.init(index: 1, negative: false))
        XCTAssertNotEqual(first, feature.previewStageToken)
        XCTAssertEqual(feature.previewStage, .init(index: 1, negative: false))
        XCTAssertEqual(memory.writes, 0)
        await feature.requestNavigation(.gesture("left"))
        XCTAssertNil(feature.previewStageToken)
    }
}

extension SettingsFeatureModelTests {

    func testStageCountReductionRetainsSelectedDirection() async throws {
        let memory = Memory()
        let index = try XCTUnwrap(memory.configuration.profiles[0].gestureBindings.firstIndex { $0.id == "top" })
        memory.configuration.profiles[0].fixtureGesture(index) { binding in binding.configureCustomFixture(stageCount: 3) }
        let model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.gesture("top"))
        model.selectStage(.init(index: 2, negative: true))
        var next = memory.configuration
        next.profiles[0].fixtureGesture(index) { binding in binding.configureCustomFixture(stageCount: 1) }
        model.receiveExternalConfiguration(next)
        XCTAssertEqual(model.previewStage, .init(index: 0, negative: true))
        XCTAssertEqual(memory.writes, 0)
    }
    func testWindowSourceConfirmationPreservesOtherSettingsAndRejectsAReusedDraft() async throws {
        let memory = Memory(), model = SettingsFeatureModel(dependencies: memory.dependencies)
        let definition = try XCTUnwrap(model.templateDefinitions.first { $0.reference.gestureID == "quarters" })
        let top = try XCTUnwrap(model.gestures.first { $0.startRegion == .top })
        XCTAssertTrueValue(await model.applyGesture(definition.reference, to: top, profileID: model.selectedProfileID))
        let source = try XCTUnwrap(model.gestures.first { $0.startRegion == .top })
        let original = model.configuration, writes = memory.writes
        let draft = GestureSourceChangeDraft(original: source, content: .customCopy)
        XCTAssertEqual(model.configuration, original); XCTAssertEqual(memory.writes, writes)
        XCTAssertTrue(draft.matches(source))
        XCTAssertTrueValue(await model.confirmGestureSourceChange(draft, profileID: AppProfile.defaultID))
        let custom = try XCTUnwrap(model.gestures.first { $0.startRegion == .top })
        XCTAssertTrue(custom.editingPolicy.allowsStructuralChanges)
        XCTAssertEqual(custom.interaction.behaviorContract(trigger: custom.triggerConfiguration), source.behaviorContract)
        XCTAssertEqual(custom.fullRangeDistance, source.fullRangeDistance)
        XCTAssertEqual(custom.neutralDistance, source.neutralDistance)
        XCTAssertEqual(custom.triggerConfiguration, source.triggerConfiguration)
        XCTAssertEqual(model.configuration.profiles.dropFirst(), original.profiles.dropFirst())
        XCTAssertEqual(model.configuration.defaultProfile.gestureBindings.filter { $0.startRegion != .top }, original.defaultProfile.gestureBindings.filter { $0.startRegion != .top })
        XCTAssertEqual(memory.writes, writes + 1)
        XCTAssertFalseValue(await model.confirmGestureSourceChange(draft, profileID: AppProfile.defaultID))
        XCTAssertEqual(memory.writes, writes + 1)
    }
    func testSourceReviewRejectsChangedBindingAndContentWithoutPublishing() async throws {
        let memory = Memory()
        var definitions = AppPackageResources.initialGestures
        var dependencies = memory.dependencies
        dependencies.contentCatalog = { config, locale, _ in try .fixture(configuration: config, locale: locale, gestures: definitions) }
        let model = SettingsFeatureModel(dependencies: dependencies)
        let source = try XCTUnwrap(model.gestures.first)
        let definition = try XCTUnwrap(definitions.first { $0.reference.gestureID == "quarters" })
        let draft = GestureSourceChangeDraft(original: source, content: .template(definition))
        var changed = source; changed.armingSeconds += 0.02
        XCTAssertTrueValue(await model.updateGesture(changed, profileID: model.selectedProfileID))
        let after = model.configuration, writes = memory.writes
        XCTAssertFalseValue(await model.confirmGestureSourceChange(draft, profileID: AppProfile.defaultID))
        XCTAssertEqual(model.configuration, after); XCTAssertEqual(memory.writes, writes)
        let currentDraft = GestureSourceChangeDraft(original: changed, content: .template(definition))
        definitions.removeAll { $0.reference == definition.reference }
        model.refresh()
        XCTAssertFalseValue(await model.confirmGestureSourceChange(currentDraft, profileID: AppProfile.defaultID))
        XCTAssertEqual(memory.writes, writes)
    }
    func testSourceReviewKeepsDraftOnFailedWriteAndAppliesExplicitTargetOnRetry() async throws {
        let memory = Memory(configuration: .withSampleAppDials), model = SettingsFeatureModel(dependencies: memory.dependencies)
        let source = try XCTUnwrap(model.gestures.first { $0.startRegion == .top })
        let definition = try XCTUnwrap(model.templateDefinitions.first { $0.reference.gestureID == "quarters" })
        let draft = GestureSourceChangeDraft(original: source, content: .template(definition))
        let before = model.configuration
        await model.requestNavigation(.profile("safari"))
        memory.rejectWrites = true
        XCTAssertFalseValue(await model.confirmGestureSourceChange(draft, profileID: AppProfile.defaultID))
        XCTAssertEqual(model.configuration, before); XCTAssertTrue(draft.matches(source)); XCTAssertEqual(memory.writes, 0)
        memory.rejectWrites = false
        XCTAssertTrueValue(await model.confirmGestureSourceChange(draft, profileID: AppProfile.defaultID))
        XCTAssertEqual(model.selectedProfileID, "safari")
        XCTAssertEqual(model.configuration.profiles.dropFirst(), before.profiles.dropFirst())
        XCTAssertEqual(model.configuration.defaultProfile.gestureBindings.first { $0.startRegion == .top }?.authoredOrigin, definition.reference.origin)
        XCTAssertEqual(memory.writes, 1)
    }
    func testLibrarySearchFindsWindowGesturesAndExcludesDeferredPresets() throws {
        let definitions = AppPackageResources.initialGestures, presets = (try! NativeContentCatalog(configuration: .demo, sources: .app, locale: "en", hostVersion: AuthoringCompatibility.minimumHostVersion)).configurations
        XCTAssertTrue(presets.isEmpty)
        XCTAssertEqual(definitions.filter(\.isDial).count, 1)
        let window = try XCTUnwrap(definitions.first)
        let found = TemplateLibraryResults(query: window.displayTitle, section: .packages, definitions: definitions, presets: presets)
        XCTAssertTrue(found.gestures.contains { $0.reference == window.reference })
        let absent = TemplateLibraryResults(query: "no-matching-content-832", section: .packages, definitions: definitions, presets: presets)
        XCTAssertTrue(absent.isEmpty)
        let browsing = TemplateLibraryResults(query: "  ", section: .appConfigurations, definitions: definitions, presets: presets)
        XCTAssertEqual(browsing.appConfigurations, presets)
    }
    func testTemplateCenterBrowsingAndCancelNeverChangeConfigurationOrActiveProfile() async throws {
        let memory = Memory(configuration: .withSampleAppDials)
        let owner = SettingsFeatureModel(dependencies: memory.dependencies)
        let item = TemplateLibraryItem.template(owner.templateDefinitions[0].reference)
        owner.selectTemplateLibraryItem(item)
        owner.templateCenterSection = .packages; owner.templateCenterQuery = "Window"
        let other = try XCTUnwrap(owner.configuration.profiles.first { !$0.isDefault })
        await owner.requestNavigation(.profile(other.id))
        XCTAssertEqual(owner.librarySelection, item)
        XCTAssertEqual(owner.templateCenterSection, .packages); XCTAssertEqual(owner.templateCenterQuery, "Window")
        owner.beginTemplateUse(item)
        guard case .templateUse(let context) = owner.presentedSheet else { return XCTFail("Missing use flow") }
        let target = try XCTUnwrap(context.targets(in: .global).first)
        let preparedReview = await owner.reviewTemplateUse(context, destination: .global, region: target.startRegion)
        XCTAssertNotNil(preparedReview)
        XCTAssertEqual(owner.selectedProfileID, other.id)
        owner.dismissSheet()
        XCTAssertEqual(memory.writes, 0)
        XCTAssertEqual(owner.configuration, memory.configuration)
        XCTAssertEqual(owner.librarySelection, item)
    }
    func testTemplateCenterAppliesOnlyExplicitDestinationAndNavigatesAfterAcceptedWrite() async throws {
        let memory = Memory(configuration: .withSampleAppDials), model = SettingsFeatureModel(dependencies: memory.dependencies)
        let item = TemplateLibraryItem.template(model.templateDefinitions[0].reference)
        model.selectTemplateLibraryItem(item); model.beginTemplateUse(item)
        guard case .templateUse(let context) = model.presentedSheet else { return XCTFail("Missing use flow") }
        let profile = try XCTUnwrap(context.previous.profiles.first { !$0.isDefault })
        let target = try XCTUnwrap(context.targets(in: .init(profile: profile)).first)
        let reviewPrepared = await model.reviewTemplateUse(context, destination: .init(profile: profile), region: target.startRegion)
        let review = try XCTUnwrap(reviewPrepared)
        XCTAssertEqual(memory.writes, 0)
        let global = model.configuration.defaultProfile
        XCTAssertTrueValue(await model.confirmTemplateUse(review, context: context))
        XCTAssertEqual(memory.writes, 1)
        XCTAssertEqual(model.configuration.defaultProfile, global)
        XCTAssertEqual(model.selectedProfileID, AppProfile.defaultID)
        XCTAssertEqual(model.librarySelection, item)
        await model.finishTemplateUse(review)
        XCTAssertEqual(model.selectedProfileID, profile.id)
        XCTAssertEqual(model.selectedGesture?.startRegion, target.startRegion)
        XCTAssertEqual(model.section, .gestures)
        XCTAssertNil(model.presentedSheet)
    }
    func testTemplateCenterRejectsStaleReviewAndFailedWriteCanRetry() async throws {
        let memory = Memory(), model = SettingsFeatureModel(dependencies: memory.dependencies)
        model.beginTemplateUse(.template(model.templateDefinitions[0].reference))
        guard case .templateUse(let context) = model.presentedSheet else { return XCTFail("Missing use flow") }
        let target = try XCTUnwrap(context.targets(in: .global).first)
        let reviewPrepared = await model.reviewTemplateUse(context, destination: .global, region: target.startRegion)
        let review = try XCTUnwrap(reviewPrepared)
        memory.rejectWrites = true
        XCTAssertFalseValue(await model.confirmTemplateUse(review, context: context))
        XCTAssertNotNil(model.presentedSheet); XCTAssertEqual(model.configuration, context.previous)
        memory.rejectWrites = false
        let retryPrepared = await model.reviewTemplateUse(context, destination: .global, region: target.startRegion)
        let retry = try XCTUnwrap(retryPrepared)
        XCTAssertTrueValue(await model.confirmTemplateUse(retry, context: context))
        XCTAssertEqual(memory.writes, 1)
        // A changed snapshot cannot be applied again, even while the same sheet remains open.
        XCTAssertFalseValue(await model.confirmTemplateUse(review, context: context))
        XCTAssertEqual(memory.writes, 1)
    }
    func testTemplateCenterExternalUpdateInvalidatesReviewWithoutOverwritingIt() async throws {
        let memory = Memory(), model = SettingsFeatureModel(dependencies: memory.dependencies)
        model.beginTemplateUse(.template(model.templateDefinitions[0].reference))
        guard case .templateUse(let context) = model.presentedSheet else { return XCTFail("Missing use flow") }
        let target = try XCTUnwrap(context.targets(in: .global).first)
        let reviewPrepared = await model.reviewTemplateUse(context, destination: .global, region: target.startRegion)
        let review = try XCTUnwrap(reviewPrepared)
        memory.configuration.profiles[0].setDialEnabled(!memory.configuration.profiles[0].isDialEnabled)
        model.receiveExternalConfiguration(memory.configuration)
        XCTAssertFalseValue(await model.confirmTemplateUse(review, context: context))
        XCTAssertEqual(model.configuration, memory.configuration); XCTAssertEqual(memory.writes, 0)
    }

    func testRestrictedTemplateCreatesMissingAppOnlyOnConfirmAndPreservesDisabledEdge() async throws {
        let memory = Memory()
        let bundleID = "com.example.TemplateTarget"
        let destination = ConfigurationDestination.application(bundleID)
        var package = windowPackage()
        package.manifest.scope = .applications(bundleIdentifiers: [bundleID])
        memory.configuration = try PackageSourceLifecycle.storing(package, in: memory.configuration)
        let globalTop = try XCTUnwrap(memory.configuration.defaultProfile.edges[.top]?.settings)
        memory.configuration.profiles[0].edges[.top] = .disabled(globalTop)
        let baseline = memory.configuration
        let model = SettingsFeatureModel(dependencies: memory.dependencies)
        let recipe = try XCTUnwrap(model.packageUnits.first { $0.id == package.manifest.id }?.gestures.first { $0.reference.gestureID == "split" })
        let item = TemplateLibraryItem.template(recipe.reference)
        model.beginTemplateUse(item)
        guard case .templateUse(let initial) = model.presentedSheet else { return XCTFail("Missing use flow") }
        XCTAssertTrue(initial.targets(in: .global).isEmpty)
        let prepared = await model.reviewTemplateUse(initial, destination: destination, region: .top)
        let review = try XCTUnwrap(prepared)
        XCTAssertEqual(review.before?.isEnabled, false)
        XCTAssertEqual(review.after?.isEnabled, false)
        model.dismissSheet()
        XCTAssertEqual(memory.configuration, baseline)
        XCTAssertEqual(memory.writes, 0)

        model.beginTemplateUse(item)
        guard case .templateUse(let next) = model.presentedSheet else { return XCTFail("Missing use flow") }
        let fresh = await model.reviewTemplateUse(next, destination: destination, region: .top)
        let confirmed = try XCTUnwrap(fresh)
        XCTAssertTrueValue(await model.confirmTemplateUse(confirmed, context: next))
        XCTAssertEqual(memory.writes, 1)
        XCTAssertEqual(memory.configuration.profiles.count, baseline.profiles.count + 1)
        let profile = try XCTUnwrap(memory.configuration.profiles.first { destination.matches($0) })
        XCTAssertEqual(profile.gestureMode(for: .top), .disabled)
        XCTAssertEqual(profile.gestureMode(for: .bottom), .inherit)
        XCTAssertEqual(memory.configuration.defaultProfile, baseline.defaultProfile)
    }

    func testTemplateRefreshRequiresNewReviewAfterConcurrentProfileCreationAndSourceUpdate() async throws {
        let memory = Memory()
        var source = windowPackage()
        memory.configuration = try PackageSourceLifecycle.storing(source, in: memory.configuration)
        let model = SettingsFeatureModel(dependencies: memory.dependencies)
        let original = try XCTUnwrap(model.templateDefinitions.first { $0.reference.source.packageID == source.manifest.id && $0.reference.gestureID == "split" })
        model.beginTemplateUse(.template(original.reference))
        guard case .templateUse(let initial) = model.presentedSheet else { return XCTFail("Missing use flow") }
        let bundleID = "com.example.ConcurrentTemplateTarget"
        let destination = ConfigurationDestination.application(bundleID)
        let prepared = await model.reviewTemplateUse(initial, destination: destination, region: .top)
        let review = try XCTUnwrap(prepared)
        let existingID = "concurrent-profile"
        memory.configuration = try ProfileConfigurationMutation.create(bundleID, id: existingID, in: memory.configuration)
        source.manifest.version = "1.1.0"
        let templateIndex = try XCTUnwrap(source.gestures.firstIndex { $0.id == "split" })

        memory.configuration = try PackageSourceLifecycle.storing(source, in: memory.configuration)
        let concurrent = memory.configuration
        model.receiveExternalConfiguration(concurrent)
        XCTAssertFalseValue(await model.confirmTemplateUse(review, context: initial))
        await model.refreshTemplateUse(initial)
        guard case .templateUse(let latest) = model.presentedSheet else { return XCTFail("Missing refreshed use flow") }
        XCTAssertNotEqual(latest.id, initial.id)
        XCTAssertEqual(latest.definition?.reference.source.packageVersion, "1.1.0")
        let refreshed = await model.reviewTemplateUse(latest, destination: destination, region: .top)
        let confirmation = try XCTUnwrap(refreshed)
        XCTAssertEqual(confirmation.profileID, existingID)
        XCTAssertEqual(memory.configuration, concurrent)
        XCTAssertEqual(memory.writes, 0)
        XCTAssertTrueValue(await model.confirmTemplateUse(confirmation, context: latest))
        XCTAssertEqual(memory.writes, 1)
        XCTAssertEqual(memory.configuration.profiles.count, concurrent.profiles.count)
    }

}

// Fault-injection snapshots stay in tests; production composition has one catalog input.
extension NativeContentCatalog {
    static func fixture(configuration: SpiraConfiguration, locale: String,
                        packages: [NativeContentPackage] = [],
                        gestures: [GestureSourceDefinition]? = nil,
                        presets: [PackageConfigurationDefinition]? = nil) throws -> Self {
        let result: NativeContentCatalog
        if packages.isEmpty { result = try Self(configuration: configuration, sources: .app, locale: locale, hostVersion: AuthoringCompatibility.minimumHostVersion) }
        else { result = try Self(bundled: packages, imported: configuration.sourcePackages.filter { package in !packages.contains { $0.id == package.manifest.id } }, locale: locale) }
        let selected: [GestureSourceDefinition]
        if let gestures {
            let known = Set(gestures.map(\.reference))
            selected = gestures + result.packages.filter { $0.source == .imported }.flatMap(\.gestures).filter { !known.contains($0.reference) }
        } else { selected = result.gestures }
        return .init(testing: result, gestures: selected, configurations: presets ?? result.configurations)
    }
}
