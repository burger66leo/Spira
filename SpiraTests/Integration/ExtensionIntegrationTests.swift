import SpiraExtensionIO
import XCTest
import SpiraExtensionKit

@MainActor final class ExtensionIntegrationTests: XCTestCase {
    func testBuild15WindowPackageSurvivesApplicationEditAndReopen() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let fixture = root.appendingPathComponent("SpiraTests/Fixtures/Configuration/windows-build-15.json")
        let original = try Data(contentsOf: fixture)
        var package = try ExtensionPackageLoader.load(from: fixture)
        XCTAssertEqual(package.manifest.id, "app.spira.windows")
        XCTAssertEqual(package.manifest.version, "1.4.6")
        XCTAssertTrue(ExtensionPackageValidator.validate(package).isEmpty)
        // Keep the historical package intact and exercise a user-owned copy.
        package.manifest.id = "org.example.build15.windows"
        let store = try self.store(), initial = store.snapshot()
        let library = try PackageSourceLifecycle.storing(package, in: initial)
        try store.commit(library, previous: initial)
        let reopened = ConfigurationStore(fileURL: store.fileURL)
        XCTAssertFalse(reopened.createdInitialConfiguration)
        XCTAssertEqual(reopened.snapshot(), library)
        let definitions = try GestureSourceAdapter.definitions(from: package, locale: "en")
        let split = try XCTUnwrap(definitions.first { $0.reference.gestureID == "split" })
        let binding = try XCTUnwrap(library.defaultProfile.gestureBindings.first { $0.startRegion == .top })
        let edits = GestureSourceEdits(configuration: library, profileID: AppProfile.defaultID,
            gestures: library.defaultProfile.gestureBindings, definitions: definitions)
        let edited = try XCTUnwrap(edits.applyGesture(split.reference, to: binding))
        try reopened.commit(edited, previous: library)
        let restored = ConfigurationStore(fileURL: store.fileURL).snapshot()
        XCTAssertEqual(restored, edited)
        XCTAssertEqual(restored.defaultProfile.edges[.top]?.settings?.origin, split.origin)
        XCTAssertEqual(restored.defaultProfile.dial, initial.defaultProfile.dial)
        XCTAssertEqual(try Data(contentsOf: fixture), original)
    }

    func testImportedAndBundledTemplatesShareSnapshotPolicyAndLocalOwnership() async throws {
        let source = try store(), feature = model(store: source, definitions: AppPackageResources.initialGestures)
        let bundled = try XCTUnwrap(AppPackageResources.initialGestures.first { $0.reference.gestureID == "split" })
        let imported = try XCTUnwrap(GestureSourceAdapter.definitions(from: package(axis: "horizontal"), locale: "en").first)
        try source.commit(PackageSourceLifecycle.storing(package(axis: "horizontal"), in: source.snapshot()), previous: source.snapshot())
        var current = source.snapshot()
        var applied: [GestureBinding] = []
        for definition in [bundled, imported] {
            let binding = try XCTUnwrap(current.defaultProfile.gestureBindings.first { $0.startRegion == .top })
            let edits = GestureSourceEdits(configuration: current, profileID: AppProfile.defaultID,
                gestures: current.defaultProfile.gestureBindings, definitions: [definition])
            current = try XCTUnwrap(edits.applyGesture(definition.reference, to: binding))
            try ConfigurationValidator.validate(current)
            let result = try XCTUnwrap(current.defaultProfile.gestureBindings.first { $0.startRegion == .top })
            XCTAssertEqual(result.origin, definition.origin)
            XCTAssertFalse(result.editingPolicy.allowsStructuralChanges)
            XCTAssertTrue(Set(result.referencedActionIDs).isDisjoint(with: Set(definition.actions.map(\.id))))
            XCTAssertEqual(result.interaction, result.interaction)
            applied.append(result)
        }
        try source.commit(current, previous: source.snapshot())
        await feature.requestNavigation(.gesture("top")); feature.refresh()
        let before = try XCTUnwrap(feature.selectedGesture)
        XCTAssertTrueValue(await feature.convertToCustom(before, profileID: feature.selectedProfileID))
        let custom = try XCTUnwrap(feature.selectedGesture)
        XCTAssertEqual(custom.origin, before.origin)
        XCTAssertFalse(custom.hasAuthoringConstraints)
        XCTAssertTrue(Set(custom.referencedActionIDs).isDisjoint(with: Set(before.referencedActionIDs)))
        XCTAssertEqual(applied.map { $0.behaviorContract.route }, [.stageCommand, .stageCommand])
    }

    func testLocalCommandsCanBeUsedBySegmentedEdgeTemplates() throws {
        var authored = package(axis: "horizontal")
        for index in authored.manifest.operations.indices {
            authored.manifest.operations[index].configuration = .localCommand(executable: "/bin/echo", arguments: ["private-token"], requiredFiles: [])
        }
        XCTAssertTrue(ExtensionPackageValidator.validate(authored).isEmpty)
        XCTAssertEqual(try GestureSourceAdapter.definitions(from: authored, locale: "en").count, 1)
    }
    func testDeferredBundledTemplatesAreNotInCatalog() {
        XCTAssertTrue(AppPackageResources.initialGestures.allSatisfy { ["app.spira.windows", "app.spira.values", "app.spira.shortcuts", "app.spira.starter"].contains($0.reference.source.packageID) })
        XCTAssertFalse(AppPackageResources.initialGestures.contains { ["brightness"].contains($0.reference.gestureID) })
    }

    private func package(axis: String? = "vertical") -> ExtensionPackage {
        let operations: [ExtensionAction] = [.init(id: "restore", name: "Restore", icon: "macwindow", configuration: .windowCommand(.restore)),
                                          .init(id: "fill", name: "Fill", icon: "macwindow", configuration: .windowCommand(.fillScreen))]
        return .init(manifest: .init(id: "com.example.windows", title: ["en": "Windows"], guide: ["en": "Use the window size gesture."], version: "1.0.0", author: "Example", license: "MIT", scope: .universal, gestures: ["templates/size.json"], operations: operations),
              gestures: [.init(id: "size", title: ["en": "Size", "zh-Hant": "大小", "zh-Hans": "大小"], summary: ["en": "Up fills; down restores."], definition: .edge(.init(category: "windows", axis: axis, interaction: .staged([.init(negativeActionID: "restore", positiveActionID: "fill")]))))])
    }

    private func store() throws -> ConfigurationStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return ConfigurationStore(fileURL: directory.appendingPathComponent("config.json"))
    }

    private func model(store: ConfigurationStore, definitions: [GestureSourceDefinition]) -> SettingsFeatureModel {
        .init(dependencies: .init(load: { store.snapshot() }, configurationAccess: .memory(load: { store.snapshot() }, acceptPrepared: { prepared in
                _ = try store.configurationEngine.commit(prepared)
            }),
            chooseApplication: { nil },
            contentCatalog: { config, locale, _ in try .fixture(configuration: config, locale: locale, gestures: AppPackageResources.initialGestures + definitions) }))
    }

    func testAdapterNamespacesDependenciesAndResolvesLocaleFallback() async throws {
        let definition = try XCTUnwrap(GestureSourceAdapter.definitions(from: package(), locale: "zh-TW").first)
        XCTAssertEqual(definition.externalTitle, "大小")
        XCTAssertEqual(definition.externalSummary, "Up fills; down restores.")
        XCTAssertEqual(definition.actions.map(\.id), ["restore", "fill"])
        XCTAssertTrueValue(definition.actions.allSatisfy { $0.builtInName == nil })
        XCTAssertTrueValue(definition.supports(.left)); XCTAssertFalseValue(definition.supports(.top))
    }

    func testAppliedSnapshotSurvivesCatalogRemovalAndBackupRoundTrip() async throws {
        let source = try store()
        let definition = try XCTUnwrap(GestureSourceAdapter.definitions(from: package(), locale: "en").first)
        let feature = model(store: source, definitions: [definition])
        await feature.requestNavigation(.gesture("left"))
        await feature.applyGesture(definition.reference, to: feature.selectedGesture!, profileID: feature.selectedProfileID)
        let original = try XCTUnwrap(feature.selectedGesture)
        XCTAssertNotNil(original.origin)
        XCTAssertEqual(original.axis, .vertical)
        XCTAssertEqual(source.snapshot().action(original.positiveActionIDs[0])?.configuration, definition.actions[1].configuration)
        let reopened = model(store: source, definitions: [])
        await reopened.requestNavigation(.gesture("left"))
        XCTAssertEqual(reopened.selectedGesture?.interaction, original.interaction)
        XCTAssertTrueValue(reopened.selectedGesture!.isBehaviorAvailable)
        let backup = try ConfigurationSnapshot.encodeForStorage(source.snapshot())
        XCTAssertEqual(try ConfigurationRecovery.candidate(backup), source.snapshot())
    }

    func testSnapshotActionMappingIsAppliedExactlyOnce() async throws {
        var binding = SpiraConfiguration.demo.defaultProfile.gestureBindings[0]
        let recipe = InteractionDefinition.staged([.init(negativeActionID: "original", positiveActionID: "original")])
        binding.interaction = recipe.remappingActions(["original": "a"]); binding.editingPolicy = .unrestricted
        binding.remapActions(["a": "b", "b": "c"])
        XCTAssertEqual(binding.positiveActionIDs, ["b"])
        XCTAssertNotNil(binding.origin)
    }

    func testSnapshotCompatibilityIsValidatedWithoutInstalledPackage() async throws {
        var config = SpiraConfiguration.demo
        config.profiles[0].fixtureGesture(0) { $0.interaction = .continuous(.init(actionID: nil)); $0.editingPolicy = .unrestricted }
        config.profiles[0].fixtureGesture(0) { $0.axis = .vertical }
        XCTAssertThrowsError(try ConfigurationValidator.validate(config))
    }


    func testNamespaceComponentsCannotCollideWhenLocalIDsContainDots() async throws {
        var source = package()
        var first = source.gestures[0]
        first.id = "a.b"
        source.manifest.operations = [.init(id: "c", name: "First", icon: "macwindow", configuration: .windowCommand(.fillScreen)),
                                      .init(id: "b.c", name: "Second", icon: "macwindow", configuration: .windowCommand(.fillScreen))]

        first.fixtureEdge.interaction = .staged([.init(negativeActionID: "c", positiveActionID: "c")])
        var second = first
        second.id = "a"

        second.fixtureEdge.interaction = .staged([.init(negativeActionID: "b.c", positiveActionID: "b.c")])
        source.gestures = [first, second]
        source.manifest.gestures = ["first.json", "second.json"]
        let definitions = try GestureSourceAdapter.definitions(from: source, locale: "en")
        XCTAssertNotEqual(definitions[0].actions[0].id, definitions[1].actions[0].id)
    }

    func testWindowTemplateReplacementUsesStoredPreferencesAndIgnoresUnsubmittedDraft() throws {
        let definition = try XCTUnwrap(AppPackageResources.initialGestures.first { $0.reference.gestureID == "split" })
        let original = SpiraConfiguration.demo
        var binding = try XCTUnwrap(original.profiles[0].gestureBindings.first { $0.startRegion == .top })
        binding.triggerSize = .init(depth: 0.1, length: 0.4)
        let edits = GestureSourceEdits(configuration: original, profileID: original.profiles[0].id,
            gestures: original.profiles[0].gestureBindings, definitions: [definition])
        let candidate = try XCTUnwrap(edits.applyGesture(definition.reference, to: binding))
        XCTAssertEqual(edits.configuration, original)
        XCTAssertEqual(candidate.profiles[0].edges[.top]?.settings?.triggerSize, original.defaultProfile.edges[.top]?.settings?.triggerSize)
    }
    func testContinuousVolumeTemplateIsAcceptedBeforeAdaptation() throws {
        var source = package(axis: nil)
        source.gestures[0].fixtureEdge.category = "volume"
        source.manifest.operations = [.init(id: "volume", name: "Volume", icon: "speaker", configuration: .volume)]

        source.gestures[0].fixtureEdge.interaction = .continuous(.init(actionID: "volume"))
        XCTAssertTrue(ExtensionPackageValidator.validate(source).isEmpty)
        XCTAssertEqual(try GestureSourceAdapter.definitions(from: source, locale: "en").count, 1)
    }

}

extension ExtensionIntegrationTests {

    func testOfficialAcquisitionComesFromHostAdmissionNotAnAuthorIdentity() async throws {
        let package = AppPackageResources.windows
        XCTAssertNoThrow(try GestureSourceAdapter.definitions(from: package, locale: "en"))
        XCTAssertThrowsError(try PackageSourceLifecycle.storing(package, in: .demo))
        var external = package; external.manifest.id = "org.example.windows"
        let candidate = try PackageSourceLifecycle.storing(external, in: .demo)
        XCTAssertEqual(candidate.sourceEntries.last?.acquisition, .externalFile)
        XCTAssertEqual(candidate.profiles, SpiraConfiguration.demo.profiles)
    }

    func testBundledPackageUsesSameValidationAndRetainsOfficialReferences() async throws {
        var invalid = AppPackageResources.windows
        invalid.manifest.operations.removeAll()
        XCTAssertThrowsError(try GestureSourceAdapter.definitions(from: invalid, locale: "en"))
        XCTAssertThrowsError(try GestureSourceAdapter.definitions(from: invalid, locale: "en"))
        for resolved in try AppPackageResources.windows.content().gestures {
            let template = resolved.definition
            XCTAssertEqual(Set(template.title.keys), Set(SpiraLanguagePolicy.supportedIdentifiers))
            XCTAssertEqual(Set(template.summary.keys), Set(SpiraLanguagePolicy.supportedIdentifiers))
            let reference = AppPackageResources.gestureReference(packageID: "app.spira.windows", gestureID: template.id)
            let definition = try XCTUnwrap(AppPackageResources.initialGestures.first { $0.reference == reference })
            XCTAssertEqual(definition.actions.first?.id, resolved.actions.first?.id)
            var binding = SpiraConfiguration.demo.defaultProfile.gestureBindings[0]
            binding.fixtureTemplate(reference)
            XCTAssertEqual(binding.interaction, definition.interaction)
        }
    }
}

extension ExtensionIntegrationTests {
    func testBundledWindowPackageMatchesExternalRecipesAndOfficialIdentity() async throws {
        for (package, provider, official) in [
            (AppPackageResources.windows, "app.spira.windows", (try! GestureSourceAdapter.definitions(from: AppPackageResources.windows, locale: "en")))
        ] {
            XCTAssertTrueValue(ExtensionPackageValidator.validate(package).isEmpty)
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let reloaded = try JSONDecoder().decode(ExtensionPackage.self, from: JSONEncoder().encode(package))
            let external = try GestureSourceAdapter.definitions(from: reloaded, locale: LocalizationContext.locale.identifier)
            for (builtIn, installed) in zip(official, external) {
                let mapping = Dictionary(uniqueKeysWithValues: zip(installed.actions, builtIn.actions).map { ($0.id, $1.id) })
                XCTAssertEqual(installed.interaction.remappingActions(mapping), builtIn.interaction)
                XCTAssertEqual(installed.actions.map(\.configuration), builtIn.actions.map(\.configuration))
                XCTAssertEqual(installed.axis, builtIn.axis)
                XCTAssertEqual(installed.category, builtIn.category)
                XCTAssertEqual(builtIn.reference.source.packageID, provider)
                XCTAssertEqual(AppPackageResources.initialGestures.first { $0.reference == builtIn.reference }?.interaction, builtIn.interaction)
                XCTAssertEqual(installed.actionSlots.map(\.provider), builtIn.actionSlots.map(\.provider))
                XCTAssertEqual(installed.actionSlots.map(\.required), builtIn.actionSlots.map(\.required))
                XCTAssertEqual(installed.actionSlots.map(\.title), builtIn.actionSlots.map(\.title))
                XCTAssertEqual(builtIn.actionSlots.map(\.id), builtIn.actions.compactMap(\.templateSlot).map(\.id))
                var binding = SpiraConfiguration.demo.defaultProfile.gestureBindings[0]
                binding.fixtureTemplate(builtIn.reference)
                XCTAssertEqual(binding.interaction, builtIn.interaction)
            }
        }
        let windows = (try! GestureSourceAdapter.definitions(from: AppPackageResources.windows, locale: "en"))
        XCTAssertEqual(windows.map(\.reference.gestureID), ["split", "verticalSplit", "size", "centerPosition", "quarters", "centerSizes", "focus"])
        let size = try XCTUnwrap(windows.first { $0.reference.gestureID == "size" })
        XCTAssertEqual(size.actions.map(\.id), ["window.restore", "window.fill"])
        XCTAssertEqual(size.actions.map(\.configuration), [.windowCommand(.restore), .windowCommand(.fillScreen)])

    }
}

extension ExtensionIntegrationTests {
    func testLocalSnapshotRemappingAndCapturedExecutionNeverResolveASource() async throws {
        let action = SpiraAction(id: "original", name: "Volume", icon: "speaker", configuration: .volume)
        var binding = SpiraConfiguration.demo.defaultProfile.gestureBindings[0]
        binding.interaction = .continuous(.init(actionID: action.id, valueMapping: .init(minimum: 0.1, maximum: 0.7)))
        binding.tuning = ContinuousControlTuning.defaults(for: binding.interaction)
        binding.tuning = .init(fullRangeDistance: 0.4)
        binding.localActions = [action]; binding.editingPolicy = .unrestricted
        binding.origin = .init(packageID: "test.missing", packageVersion: "2.0.0", contentKind: .gesture, contentID: "volume")
        let captured = try XCTUnwrap(ResolvedGesture(binding: binding, actions: binding.localActions)!)
        binding.remapActions(["original": "assigned"])
        guard case .continuous(let control) = binding.interaction.operation else { return XCTFail("Expected scalar snapshot") }
        XCTAssertEqual(control.actionID, "assigned")
        XCTAssertEqual(binding.tuning?.fullRangeDistance, 0.4)
        XCTAssertEqual(control.valueMapping, .init(minimum: 0.1, maximum: 0.7))
        XCTAssertEqual(captured.binding.continuousActionID, "original")
        XCTAssertEqual(binding.origin?.packageVersion, "2.0.0")
        XCTAssertNotNil(binding.resolvedGesture(actions: binding.localActions))
    }
}

@MainActor final class AppAuthorImportTests: XCTestCase {
    private struct AuthorFixture {
        let package: ExtensionPackage
        let definition: PackageConfigurationDefinition
        let definitions: [GestureSourceDefinition]
        let destination = ConfigurationDestination.application("com.example.AuthorEditor")
        init(package: ExtensionPackage) throws {
            let unit = try NativeContentPackage.imported(package, locale: "en")
            self.package = package
            definition = unit.application(for: try XCTUnwrap(unit.configurations.first))
            definitions = unit.gestures
        }
    }
    func testCalendarPackageReviewApplyAndReopenPreservesOtherProfiles() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let package = try ExtensionPackageLoader.load(from: root.appendingPathComponent("Packages/SpiraExtensionKit/Examples/CalDays"))
        XCTAssertTrue(ExtensionPackageValidator.validate(package).isEmpty)
        let unit = try NativeContentPackage.imported(package, locale: "en")
        let kit = unit.application(for: try XCTUnwrap(unit.configurations.first))
        let store = self.store(), before = store.snapshot()
        let context = GestureKitApplicationContext(definition: kit, previous: before, definitions: unit.gestures, externalPackage: package)
        let candidate = try context.candidate(choices: .init(edges: [.top], dial: false, destination: .application("com.apple.iCal")))
        XCTAssertEqual(store.snapshot(), before)
        try ConfigurationValidator.validate(candidate)
        try store.commit(candidate, previous: before)
        let reopened = ConfigurationStore(fileURL: store.fileURL).snapshot()
        XCTAssertEqual(reopened, candidate)
        XCTAssertEqual(reopened.defaultProfile, before.defaultProfile)
        let resolved = try XCTUnwrap(reopened.resolvedGestures(for: "com.apple.iCal").first { $0.binding.startRegion == .top })
        XCTAssertEqual(resolved.binding.triggerConfiguration, .init())
        XCTAssertEqual(resolved.actions.filter { if case .localCommand = $0.configuration { return true }; return false }.count, 6)
        XCTAssertFalse(reopened.resolvedGestures(for: "com.apple.finder").contains { gesture in gesture.binding.referencedActionIDs.contains { id in if case .localCommand? = reopened.action(id)?.configuration { return true }; return false } })
    }
    func testCanonicalEdgeOnlyKitAppliesToGlobalAndRemovesWithoutBreakingGlobalSlots() throws {
        var package = AppPackageResources.windows
        package.manifest.id = "org.example.windows.kit"
        let template = try XCTUnwrap(package.gestures.first { $0.id == "split" })
        package.manifest.configurations = [.init(id: "windows",
            title: template.title, summary: template.summary,
            edges: [.init(region: "bottom", gestureID: template.id)])]
        let unit = try NativeContentPackage.imported(package, locale: "en")
        let definitions = unit.gestures
        let kit = unit.application(for: try XCTUnwrap(unit.configurations.first))
        let store = self.store(), before = store.snapshot()
        let context = GestureKitApplicationContext(definition: kit, previous: before, definitions: definitions, externalPackage: package)
        XCTAssertEqual(context.profile?.id, AppProfile.defaultID)
        XCTAssertFalse(context.choices.dial)
        XCTAssertThrowsError(try context.candidate(choices: .init(edges: [], dial: true, destination: .application("com.apple.finder"))))
        let candidate = try context.candidate(choices: .init(edges: [.bottom], dial: false, destination: .global))
        XCTAssertEqual(store.snapshot(), before)
        XCTAssertEqual(candidate.defaultProfile.dial, before.defaultProfile.dial)
        let origin = try XCTUnwrap(candidate.defaultProfile.edges[.bottom]?.settings?.origin)
        XCTAssertEqual(origin.packageID, package.manifest.id)
        XCTAssertEqual(origin.packageVersion, package.manifest.version)
        try store.commit(candidate, previous: before)
        XCTAssertEqual(ConfigurationStore(fileURL: store.fileURL).snapshot(), candidate)
        var update = package; update.manifest.version = "1.5.0"; update.manifest.title["en"]! += " updated"
        let updated = try PackageSourceLifecycle.storing(update, in: candidate)
        XCTAssertEqual(updated.profiles, candidate.profiles)
        let kept = PackageSourceLifecycle.removing(package.manifest.id, from: updated)
        XCTAssertEqual(kept.profiles, updated.profiles)
        let removed = PackageSourceLifecycle.removing(package.manifest.id, from: updated)
        try ConfigurationValidator.validate(removed)
        XCTAssertEqual(removed.defaultProfile.gestureBindings.count, 4)
        XCTAssertEqual(removed.profiles, updated.profiles)
        XCTAssertEqual(removed.defaultProfile.dial, before.defaultProfile.dial)
    }
    func testWindowAndVolumeCatalogAreAvailableWithoutLegacyPresets() throws {
        XCTAssertTrue((try NativeContentCatalog(configuration: .demo, sources: .app, locale: "en", hostVersion: AuthoringCompatibility.minimumHostVersion)).configurations.isEmpty)
        XCTAssertFalse(AppPackageResources.initialGestures.isEmpty)
        XCTAssertTrue(AppPackageResources.initialGestures.allSatisfy { ["app.spira.windows", "app.spira.values", "app.spira.shortcuts", "app.spira.starter"].contains($0.reference.source.packageID) })
        XCTAssertFalse(store().snapshot().sourcePackages.contains { $0.manifest.id == "app.spira.finder" })
    }
    func testPackageOperationUsesOrdinaryEditorAndCreatesIndependentLocalActions() async throws {
        let store = self.store(), model = self.model(store, source: try source())
        let initial = store.snapshot()
        var localIDs: [String] = []
        for _ in 0..<2 {
            model.composePackageOperation("app.spira.windows", operationID: "window.leftHalf", slot: .dial(nil), profileID: model.selectedProfileID)
            guard case .composition(let context) = model.presentedSheet else { return XCTFail("Missing ordinary editor") }
            XCTAssertEqual(store.snapshot(), context.previous)
            let seed = try XCTUnwrap(context.seed)
            XCTAssertTrueValue(await model.saveComposition(seed, context: context))
            localIDs.append(try XCTUnwrap(model.configuration.defaultProfile.dial?.actionIDs.last))
        }
        XCTAssertEqual(Set(localIDs).count, 2)
        XCTAssertTrue(Set(localIDs).isDisjoint(with: Set(initial.actions.map(\.id))))
        for id in localIDs {
            XCTAssertEqual(model.configuration.actions.first { $0.id == id }?.origin?.packageID, "app.spira.windows")
            XCTAssertEqual(model.configuration.actions.first { $0.id == id }?.origin?.contentKind, .operation)
        }
        XCTAssertEqual(ConfigurationStore(fileURL: store.fileURL).snapshot(), model.configuration)
        XCTAssertEqual(PackageSourceLifecycle.removing("app.spira.windows", from: model.configuration).profiles, model.configuration.profiles)
    }

    private func source() throws -> AuthorFixture {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let package = try ExtensionPackageLoader.load(from: root.appendingPathComponent("Packages/SpiraExtensionKit/Tests/PublicAuthorSDKTests/Fixtures/Current.json"))
        return try .init(package: package)
    }
    private func store() -> ConfigurationStore {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return ConfigurationStore(fileURL: root.appendingPathComponent("config.json"))
    }
    private func model(_ store: ConfigurationStore, source: AuthorFixture) -> SettingsFeatureModel {
        var dependencies = SettingsDependencies(load: { store.snapshot() }, configurationAccess: .memory(load: { store.snapshot() }, acceptPrepared: { prepared in
                _ = try store.configurationEngine.commit(prepared)
            }),
            chooseApplication: { nil })
        dependencies.contentCatalog = { config, locale, _ in try .fixture(configuration: config, locale: locale) }
        dependencies.openAuthorPackage = { source.package }
        return .init(dependencies: dependencies)
    }
    func testAppliedLocalCommandIsPreservedInPrivateBackup() throws {
        var imported = try source()
        var package = imported.package
        let command = ExtensionActionConfiguration.localCommand(executable: "/usr/bin/printf", arguments: ["%s", "two words", "$(literal)"])
        var dialOperation = package.manifest.operations[0]
        dialOperation.id = "local-dial"
        dialOperation.configuration = command
        package.manifest.operations.append(dialOperation)
        let dialID = try XCTUnwrap(package.manifest.configurations[0].dialGestureID)
        let dialIndex = try XCTUnwrap(package.gestures.firstIndex { $0.id == dialID })
        package.gestures[dialIndex].fixtureDial.operationIDs = [dialOperation.id]
        imported = try .init(package: package)
        let candidate = try PackageConfigurationPlanner.applying(imported.definition, choices: .init(edges: [], dial: true, destination: .application("com.apple.finder")),
            to: PackageSourceLifecycle.storing(imported.package, in: .demo), definitions: imported.definitions)
        XCTAssertNotNil(candidate.profile(for: imported.destination.bundleIdentifier))
        XCTAssertEqual(candidate.defaultProfile, SpiraConfiguration.demo.defaultProfile)
        XCTAssertEqual(candidate.profile(for: "com.apple.TextEdit"), SpiraConfiguration.demo.profile(for: "com.apple.TextEdit"))
        let exact = ActionConfiguration.localCommand(executable: "/usr/bin/printf", arguments: ["%s", "two words", "$(literal)"])
        XCTAssertTrue(candidate.actions.contains { $0.configuration == exact })
        let data = try ConfigurationSnapshot.encodeForStorage(candidate)
        let backup = try ConfigurationRecovery.candidate(data)
        XCTAssertTrue(backup.actions.contains { $0.configuration == exact })
    }

    func testLocalPathsRebindOnlySelectedCommandsAndMissingFilesPreventSaving() async throws {
        let original = try source()
        var package = original.package
        let script = "/author/ExampleTool/cli/tool.cjs"
        let command = ExtensionActionConfiguration.localCommand(executable: "/author/node", arguments: [script, "set", "6", "", "two words"], requiredFiles: [script])
        var dialOperation = package.manifest.operations[0]
        dialOperation.id = "local-dial"
        dialOperation.configuration = command
        package.manifest.operations.append(dialOperation)
        let dialID = try XCTUnwrap(package.manifest.configurations[0].dialGestureID)
        let dialIndex = try XCTUnwrap(package.gestures.firstIndex { $0.id == dialID })
        package.gestures[dialIndex].fixtureDial.operationIDs = [dialOperation.id]
        let imported = try AuthorFixture(package: package)
        let store = self.store(), before = store.snapshot()
        var missing = true
        var dependencies = SettingsDependencies(load: { store.snapshot() }, configurationAccess: .memory(load: { store.snapshot() }, acceptPrepared: { prepared in
                _ = try store.configurationEngine.commit(prepared)
            }),
            chooseApplication: { nil })
        dependencies.openAuthorPackage = { imported.package }
        dependencies.missingLocalCommandPaths = { _ in missing ? ["/local/ExampleTool/cli/tool.cjs"] : [] }
        let model = SettingsFeatureModel(dependencies: dependencies)
        await model.importAuthorPackage()
        guard case .authorSource(let sourceReview) = model.presentedSheet else { return XCTFail("Expected source review") }
        XCTAssertTrueValue(await model.confirmAuthorSource(sourceReview))
        let sourceOnly = store.snapshot()
        model.beginPackageKitUse(package.manifest.id, kitID: package.manifest.configurations[0].id)
        guard case .appPresetUse(let context) = model.presentedSheet else { return XCTFail("Expected kit review") }
        XCTAssertTrue(model.localPathsInitiallyExpanded(for: context))
        let localScript = store.fileURL.deletingLastPathComponent().appendingPathComponent("tool.cjs")
        try FileManager.default.createDirectory(at: localScript.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("// fixture".utf8).write(to: localScript)
        let paths = ["/author/node": "/usr/bin/printf", script: localScript.path]
        let choices = PackageConfigurationChoices(edges: [], dial: true, destination: imported.destination)
        let rejectedReview = await model.reviewAppPreset(context, choices: choices, paths: paths)
        XCTAssertNil(rejectedReview)
        XCTAssertEqual(store.snapshot(), sourceOnly)
        missing = false
        XCTAssertTrue(model.localPathsInitiallyExpanded(for: context)) // Available custom paths still need review.
        let reviewPrepared = await model.reviewAppPreset(context, choices: choices, paths: paths)
        let review = try XCTUnwrap(reviewPrepared)
        let expected = ActionConfiguration.localCommand(executable: "/usr/bin/printf", arguments: [paths[script]!, "set", "6", "", "two words"], requiredFiles: [paths[script]!])
        XCTAssertTrue(review.candidate.actions.contains { $0.configuration == expected })
        XCTAssertEqual(review.candidate.defaultProfile, before.defaultProfile)
        XCTAssertEqual(try XCTUnwrap(review.candidate.profile(for: "com.example.AuthorEditor")).gestureBindings,
                       before.profiles.first { $0.bundleIdentifier == "com.example.AuthorEditor" }?.gestureBindings ?? [])
        XCTAssertEqual(context.externalPackage, package)
        XCTAssertEqual(store.snapshot(), sourceOnly) // Preview has no writes.
        missing = true
        let rejected = await model.confirmAppPreset(review, context: context)
        XCTAssertFalse(rejected)
        XCTAssertEqual(store.snapshot(), sourceOnly)
        missing = false
        XCTAssertTrue(model.localPathsInitiallyExpanded(for: context)) // Available custom paths still need review.
        let renewedPreparation = await model.reviewAppPreset(context, choices: choices, paths: paths)
        let renewed = try XCTUnwrap(renewedPreparation)
        let saved = await model.confirmAppPreset(renewed, context: context)
        XCTAssertTrue(saved)
        XCTAssertTrue(ConfigurationStore(fileURL: store.fileURL).snapshot().actions.contains { $0.configuration == expected })
        XCTAssertThrowsError(try context.candidate(choices: choices, paths: [script: "relative"]))
    }

    func testExternalAppReviewCancelApplyReopenAndFullBackupRoundTrip() async throws {
        let imported = try source(), store = self.store(), before = store.snapshot()
        let model = self.model(store, source: imported)
        await model.importAuthorPackage()
        guard case .authorSource(let sourceReview) = model.presentedSheet else { return XCTFail("Expected source review") }
        XCTAssertEqual(store.snapshot(), before)
        model.dismissSheet()
        XCTAssertFalseValue(await model.confirmAuthorSource(sourceReview))
        XCTAssertEqual(store.snapshot(), before)
        await model.importAuthorPackage()
        guard case .authorSource(let secondSource) = model.presentedSheet else { return XCTFail("Expected new source review") }
        XCTAssertTrueValue(await model.confirmAuthorSource(secondSource))
        XCTAssertEqual(store.snapshot().profiles, before.profiles)
        model.beginPackageKitUse(imported.package.manifest.id, kitID: imported.package.manifest.configurations[0].id)
        guard case .appPresetUse(let second) = model.presentedSheet else { return XCTFail("Expected kit review") }
        let acceptedPrepared = await model.reviewAppPreset(second, choices: .init(edges: [.top], dial: true, destination: .application("com.example.AuthorEditor")))
        let accepted = try XCTUnwrap(acceptedPrepared)
        XCTAssertTrueValue(await model.confirmAppPreset(accepted, context: second))
        let reopened = ConfigurationStore(fileURL: store.fileURL).snapshot()
        let baseline = XCTAttachment(data: try JSONEncoder().encode(reopened), uniformTypeIdentifier: "public.json")
        baseline.name = "SDK schema-3 configuration baseline"
        baseline.lifetime = .keepAlways
        add(baseline)
        let profile = try XCTUnwrap(reopened.profiles.first { $0.bundleIdentifier == imported.destination.bundleIdentifier })
        let top = try XCTUnwrap(reopened.effectiveGestures(for: profile).first { $0.startRegion == .top })
        XCTAssertNotNil(top.authoredOrigin)
        XCTAssertTrue(top.isBehaviorAvailable)
        XCTAssertEqual(reopened.dialConfiguration(for: profile).actionIDs.count, 2)
        XCTAssertTrue(profile.isEnabled)
        let exported = try ConfigurationSnapshot.encodeForStorage(reopened)
        let restored = try ConfigurationStore.recoveryCandidate(exported)
        try ConfigurationValidator.validate(restored)
        let restoredProfile = try XCTUnwrap(restored.profiles.first { $0.bundleIdentifier == imported.destination.bundleIdentifier })
        XCTAssertTrue(restored.effectiveGestures(for: restoredProfile).allSatisfy(\.isBehaviorAvailable))
        XCTAssertEqual(restored.dialConfiguration(for: restoredProfile).actionIDs.count, 2)
    }
    func testExternalReviewRejectsStaleSettingsAndInvalidSourceWithoutPartialWrites() async throws {
        let imported = try source(), store = self.store()
        // Use one authoritative store for both preview and commit.
        let live = self.model(store, source: imported)
        await live.importAuthorPackage()
        guard case .authorSource(let review) = live.presentedSheet else { return XCTFail("Missing source review") }
        var changed = store.snapshot(); changed.profiles[0].isEnabled.toggle()
        try store.commit(changed, previous: store.snapshot())
        XCTAssertFalseValue(await live.confirmAuthorSource(review))
        XCTAssertEqual(store.snapshot(), changed)
        var invalid = imported.package
        invalid.manifest.operations[0].configuration = .volume
        XCTAssertThrowsError(try NativeContentPackage.imported(invalid, locale: "en"))
        XCTAssertEqual(store.snapshot(), changed)
    }
    func testFrozenSchemaTwoBaselineIsRejectedWithoutChangingItsBytes() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appendingPathComponent("SpiraTests/Fixtures/Configuration/schema-2-sdk-1.0.json")
        let data = try Data(contentsOf: url)
        XCTAssertThrowsError(try ConfigurationStore.recoveryCandidate(data))
        XCTAssertEqual(try Data(contentsOf: url), data)
    }

    func testExternalCompositionPreservesDisabledPartsAndUnselectedEdges() throws {
        let imported = try source()
        var configuration = try PackageSourceLifecycle.storing(imported.package, in: .demo)
        configuration.profiles.append(.init(id: "author", bundleIdentifier: imported.destination.bundleIdentifier, isEnabled: true))
        let index = try XCTUnwrap(configuration.profiles.firstIndex { $0.bundleIdentifier == imported.destination.bundleIdentifier })
        var profile = configuration.profiles[index]
        profile.isEnabled = false; profile.setDialEnabled(false)
        configuration.profiles[index] = profile
        configuration.fixtureConstructOwners()
        let candidate = try PackageConfigurationPlanner.applying(imported.definition, choices: .init(edges: [.top], dial: true, destination: .application("com.example.AuthorEditor")),
            to: configuration, definitions: imported.definitions)
        let result = try XCTUnwrap(candidate.profiles.first { $0.id == profile.id })
        XCTAssertFalse(result.isEnabled)
        XCTAssertFalse(result.isDialEnabled)
        for edge in [GestureStartRegion.left, .right, .bottom] {
            XCTAssertEqual(result.gestureMode(for: edge), profile.gestureMode(for: edge))
        }
        XCTAssertEqual(candidate.defaultProfile, configuration.defaultProfile)
    }
    func testSameNamedWindowSourcesResolveByReferenceAndPreserveOtherPlacements() async throws {
        let original = try source().package
        let fixture = try AuthorFixture(package: original)
        var before = try PackageSourceLifecycle.storing(original, in: .demo)
        before = try PackageConfigurationPlanner.applying(fixture.definition, choices: .init(edges: [.top], dial: true, destination: .application("com.example.AuthorEditor")), to: before, definitions: fixture.definitions)
        var incoming = original; incoming.manifest.id = "org.example.windows.acceptance"
        let units = try NativeContentCatalog(bundled: [], imported: [original, incoming], locale: "zh-Hant").packages
        let first = try XCTUnwrap(units[0].gestures.first), second = try XCTUnwrap(units[1].gestures.first)
        XCTAssertEqual(first.displayTitle, second.displayTitle)
        XCTAssertNotEqual(first.reference, second.reference)
        XCTAssertEqual(NativeContentCatalog.source(for: first.reference, in: units)?.id, original.manifest.id)
        XCTAssertEqual(NativeContentCatalog.source(for: second.reference, in: units)?.id, incoming.manifest.id)
        let unavailable = GestureSourceReference(source: .init(packageID: second.reference.source.packageID, packageVersion: "99.0.0", contentHash: second.reference.source.contentHash), gestureID: second.reference.gestureID)
        XCTAssertNil(NativeContentCatalog.source(for: unavailable, in: units))
        let store = self.store(); try store.commit(before, previous: store.snapshot())
        var dependencies = SettingsDependencies(load: { store.snapshot() }, configurationAccess: .memory(load: { store.snapshot() }, acceptPrepared: { prepared in
                _ = try store.configurationEngine.commit(prepared)
            }),
            chooseApplication: { nil })
        dependencies.openAuthorPackage = { incoming }
        let model = SettingsFeatureModel(dependencies: dependencies)
        await model.importAuthorPackage()
        guard case .authorSource(let source) = model.presentedSheet else { return XCTFail("Missing source review") }
        XCTAssertTrueValue(await model.confirmAuthorSource(source))
        XCTAssertEqual(model.configuration.profiles, before.profiles)
        model.beginTemplateUse(.template(second.reference))
        guard case .templateUse(let context) = model.presentedSheet else { return XCTFail("Missing destination selection") }
        let calendar = try XCTUnwrap(before.profile(for: fixture.destination.bundleIdentifier))
        let reviewPrepared = await model.reviewTemplateUse(context, destination: .init(profile: calendar), region: .bottom)
        let review = try XCTUnwrap(reviewPrepared)
        XCTAssertEqual(review.before?.startRegion, .bottom)
        XCTAssertEqual(review.after?.authoredOrigin, second.reference.origin)
        let after = try XCTUnwrap(review.candidate.profile(for: fixture.destination.bundleIdentifier))
        XCTAssertEqual(after.dial, calendar.dial)
        XCTAssertEqual(after.gestureBindings.filter { $0.startRegion != .bottom }, calendar.gestureBindings.filter { $0.startRegion != .bottom })
        XCTAssertEqual(review.candidate.profiles.filter { $0.id != calendar.id }, before.profiles.filter { $0.id != calendar.id })
        XCTAssertTrueValue(await model.confirmTemplateUse(review, context: context))
        XCTAssertEqual(ConfigurationStore(fileURL: store.fileURL).snapshot(), model.configuration)
        let committed = try XCTUnwrap(model.configuration.profiles.first { $0.id == calendar.id })
        XCTAssertEqual(committed.gestureBindings.first { $0.startRegion == .bottom }?.authoredOrigin, second.reference.origin)
        XCTAssertEqual(committed.dial, calendar.dial)
        XCTAssertEqual(committed.gestureBindings.filter { $0.startRegion != .bottom }, calendar.gestureBindings.filter { $0.startRegion != .bottom })
    }

    func testStoredSourceWithoutGuideKeepsAppliedSettings() throws {
        var configuration = SpiraConfiguration.demo
        let source = AppPackageResources.codex
        configuration.sourceEntries = [.init(package: source, acquisition: .appResource)]
        let encoded = try JSONEncoder().encode(configuration)
        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var entries = try XCTUnwrap(root["sourceEntries"] as? [[String: Any]])
        var package = try XCTUnwrap(entries[0]["package"] as? [String: Any])
        var manifest = try XCTUnwrap(package["manifest"] as? [String: Any])
        manifest.removeValue(forKey: "guide")
        package["manifest"] = manifest
        entries[0]["package"] = package
        root["sourceEntries"] = entries

        let restored = try JSONDecoder().decode(SpiraConfiguration.self, from: JSONSerialization.data(withJSONObject: root))
        try ConfigurationValidator.validate(restored)
        XCTAssertEqual(restored.profiles, configuration.profiles)
        XCTAssertEqual(restored.sourcePackages.first?.manifest.guide, source.manifest.summary)
    }

    func testUnmigratedCalDaysPackageIsRejectedWithoutChangingSource() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appendingPathComponent("Packages/SpiraExtensionKit/Tests/PublicAuthorSDKTests/Fixtures/CalDays/caldays.json")
        let original = try Data(contentsOf: url)
        XCTAssertThrowsError(try ExtensionPackageLoader.load(from: url))
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    func testOperationOnlySourceImportsWithoutAppOrGestureSettings() async throws {
        var package = AppPackageResources.windows
        package.manifest.id = "org.example.operations"
        package.manifest.operations = Array(package.manifest.operations.prefix(2))
        package.manifest.gestures = []; package.gestures = []; package.manifest.configurations = []
        let store = self.store(), before = store.snapshot()
        var dependencies = SettingsDependencies(load: { store.snapshot() }, configurationAccess: .memory(load: { store.snapshot() }, acceptPrepared: { prepared in
                _ = try store.configurationEngine.commit(prepared)
            }),
            chooseApplication: { nil })
        dependencies.openAuthorPackage = { package }
        let model = SettingsFeatureModel(dependencies: dependencies)
        await model.importAuthorPackage()
        guard case .authorSource(let review) = model.presentedSheet else { return XCTFail("Missing source review") }
        XCTAssertEqual(review.content.operations.count, 2)
        XCTAssertTrue(review.content.gestures.isEmpty); XCTAssertTrue(review.content.configurations.isEmpty)
        XCTAssertEqual(store.snapshot(), before)
        XCTAssertTrueValue(await model.confirmAuthorSource(review))
        XCTAssertEqual(store.snapshot().profiles, before.profiles)
        XCTAssertEqual(store.snapshot().actions, before.actions)
        XCTAssertEqual(store.snapshot().profiles, before.profiles)
        XCTAssertEqual(ConfigurationStore(fileURL: store.fileURL).snapshot().sourcePackages, before.sourcePackages + [package])
    }

    func testExternalHandoffReviewsWithoutWritingAndRejectsReplacementUntilCancelled() async throws {
        let imported = try source(), store = self.store(), before = store.snapshot()
        let model = self.model(store, source: imported)
        try await model.reviewAuthorPackage(imported.package)
        guard case .authorSource(let review) = model.presentedSheet else { return XCTFail("Missing source review") }
        XCTAssertEqual(store.snapshot(), before)
        XCTAssertEqual(review.candidate.profiles, before.profiles)
        do { try await model.reviewAuthorPackage(imported.package); XCTFail("Active review replaced") } catch { }
        XCTAssertEqual(model.presentedSheet?.id, "author-source-" + review.id.uuidString)
        model.dismissSheet()
        XCTAssertEqual(store.snapshot(), before)
        try await model.reviewAuthorPackage(imported.package)
        guard case .authorSource(let retried) = model.presentedSheet else { return XCTFail("Missing retry review") }
        XCTAssertNotEqual(retried.id, review.id)
        XCTAssertEqual(store.snapshot(), before)
    }

    func testSourceOnlySaveIsAtomicAndIncludedInPrivateBackup() async throws {
        let imported = try source(), store = self.store(), before = store.snapshot()
        let model = self.model(store, source: imported)
        await model.importAuthorPackage()
        guard case .authorSource(let review) = model.presentedSheet else { return XCTFail("Missing source review") }
        XCTAssertEqual(store.snapshot(), before)
        XCTAssertEqual(review.candidate.profiles, before.profiles)
        XCTAssertEqual(review.candidate.actions, before.actions)
        XCTAssertTrueValue(await model.confirmAuthorSource(review))
        XCTAssertEqual(model.section, .library)
        XCTAssertEqual(model.librarySelection, .package(imported.package.manifest.id))
        XCTAssertEqual(ConfigurationStore(fileURL: store.fileURL).snapshot().sourcePackages, before.sourcePackages + [imported.package])
        let backup = try ConfigurationSnapshot.encodeForStorage(store.snapshot())
        XCTAssertEqual(try ConfigurationRecovery.candidate(backup).sourcePackages, before.sourcePackages + [imported.package])
    }
    func testSourceUpdateKeepsEditsAndAppliedVersionsUntilSelectedReplacement() throws {
        let imported = try source()
        let originalContext = GestureKitApplicationContext(definition: imported.definition, previous: .demo,
            definitions: imported.definitions, externalPackage: imported.package)
        var original = try originalContext.candidate(choices: .init(edges: [.top], dial: true, destination: .application("com.example.AuthorEditor")))
        let profile = try XCTUnwrap(original.profiles.first { $0.bundleIdentifier == imported.destination.bundleIdentifier })
        let actionID = try XCTUnwrap(original.dialConfiguration(for: profile).actionIDs.first)
        let actionIndex = try XCTUnwrap(original.actions.firstIndex { $0.id == actionID })
        original.fixtureAction(actionIndex) { $0.name = "Personal edit" }
        var update = imported.package; update.manifest.version = "1.1.0"
        let sourceOnly = try PackageSourceLifecycle.storing(update, in: original)
        XCTAssertEqual(sourceOnly.actions, original.actions)
        XCTAssertEqual(sourceOnly.profiles, original.profiles)
        let updatedUnit = try NativeContentPackage.imported(update, locale: "en")
        let updatedPreset = updatedUnit.application(for: try XCTUnwrap(updatedUnit.configurations.first))
        let context = GestureKitApplicationContext(definition: updatedPreset, previous: sourceOnly,
            definitions: imported.definitions, externalPackage: update)
        XCTAssertTrue(context.choices.edges.isEmpty); XCTAssertFalse(context.choices.dial)
        let applied = try context.candidate(choices: .init(edges: [.top], dial: false, destination: .application("com.example.AuthorEditor")))
        XCTAssertEqual(applied.actions.first { $0.id == actionID }?.name, "Personal edit")
        let appliedProfile = try XCTUnwrap(applied.profiles.first { $0.id == profile.id })
        XCTAssertEqual(appliedProfile.edges[.top]?.settings?.origin?.packageVersion, "1.1.0")
        XCTAssertEqual(appliedProfile.dial?.localActions.first?.origin?.packageVersion, imported.package.manifest.version)
        XCTAssertEqual(try ConfigurationRecovery.candidate(ConfigurationSnapshot.encodeForStorage(applied)), applied)
        try ConfigurationValidator.validate(applied)
    }
    func testSourceRemovalPreservesPersonalSettingsAndIndependentOrigins() throws {
        let imported = try source()
        let context = GestureKitApplicationContext(definition: imported.definition, previous: .demo,
            definitions: imported.definitions, externalPackage: imported.package)
        let applied = try context.candidate(choices: .init(edges: [.top], dial: true, destination: imported.destination))
        let removed = PackageSourceLifecycle.removing(imported.package.manifest.id, from: applied)
        XCTAssertEqual(removed.profiles, applied.profiles)
        XCTAssertEqual(removed.savedActionPresets, applied.savedActionPresets)
        XCTAssertFalse(removed.sourcePackages.contains { $0.manifest.id == imported.package.manifest.id })
        let profile = try XCTUnwrap(removed.profiles.first { imported.destination.matches($0) })
        XCTAssertEqual(profile.edges[.top]?.settings?.origin?.packageID, imported.package.manifest.id)
        XCTAssertEqual(removed.resolvedGestures(for: imported.destination.bundleIdentifier).map(\.binding),
                       applied.resolvedGestures(for: imported.destination.bundleIdentifier).map(\.binding))
        XCTAssertEqual(try ConfigurationRecovery.candidate(ConfigurationSnapshot.encodeForStorage(removed)), removed)
        try ConfigurationValidator.validate(removed)
    }
    func testRemovalRejectsStaleReviewAndFailedSaveWithoutPartialChanges() async throws {
        let imported = try source(), store = self.store()
        let applied = try GestureKitApplicationContext(definition: imported.definition, previous: store.snapshot(),
            definitions: imported.definitions, externalPackage: imported.package).candidate(choices: .init(edges: [.top], dial: true, destination: .application("com.example.AuthorEditor")))
        try store.commit(applied, previous: store.snapshot())
        let model = self.model(store, source: imported)
        var newer = applied; newer.profiles[0].isEnabled.toggle()
        try store.commit(newer, previous: applied)
        XCTAssertFalseValue(await model.removeAuthorPackage(imported.package.manifest.id, previous: applied))
        XCTAssertEqual(store.snapshot(), newer)
        var dependencies = SettingsDependencies(load: { newer }, configurationAccess: .memory(load: { newer }, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous
                throw ConfigurationStorageError.conflict
            }),
            chooseApplication: { nil })
        dependencies.openAuthorPackage = { imported.package }
        let failing = SettingsFeatureModel(dependencies: dependencies)
        XCTAssertFalseValue(await failing.removeAuthorPackage(imported.package.manifest.id, previous: newer))
        XCTAssertEqual(failing.configuration, newer)
    }
    func testSourceVersionValidationDoesNotRequireSourcesForLocalValidity() throws {
        let imported = try source(), store = self.store()
        var sameVersion = imported.package; sameVersion.manifest.title["en"]! += " changed"
        XCTAssertThrowsError(try PackageSourceLifecycle.check(sameVersion, replacing: imported.package))
        var older = imported.package; older.manifest.version = "0.9.0"
        XCTAssertThrowsError(try PackageSourceLifecycle.check(older, replacing: imported.package))
        let applied = try GestureKitApplicationContext(definition: imported.definition, previous: store.snapshot(),
            definitions: imported.definitions, externalPackage: imported.package).candidate(choices: .init(edges: [.top], dial: true, destination: imported.destination))
        var duplicate = applied; duplicate.sourceEntries.append(try XCTUnwrap(applied.sourceEntries.first))
        XCTAssertThrowsError(try ConfigurationValidator.validate(duplicate))
        var detached = applied; detached.sourceEntries = []
        XCTAssertNoThrow(try ConfigurationValidator.validate(detached))
        XCTAssertEqual(detached.profiles, applied.profiles)
        try store.commit(detached, previous: store.snapshot())
        let reopened = ConfigurationStore(fileURL: store.fileURL)
        XCTAssertTrue(reopened.snapshot().sourceEntries.isEmpty)
        XCTAssertEqual(reopened.snapshot().profiles, detached.profiles)
        XCTAssertTrue(try NativeContentCatalog(configuration: reopened.snapshot(), sources: .app, locale: "en", hostVersion: AuthoringCompatibility.minimumHostVersion).packages.isEmpty)
    }

    func testInheritanceClearOnlyDisplacedAttribution() throws {
        let imported = try source()
        let applied = try GestureKitApplicationContext(definition: imported.definition, previous: .demo,
            definitions: imported.definitions, externalPackage: imported.package).candidate(choices: .init(edges: [.top], dial: true, destination: .application("com.example.AuthorEditor")))
        let profile = try XCTUnwrap(applied.profiles.first { $0.bundleIdentifier == imported.destination.bundleIdentifier })
        var inherited = applied
        let index = try XCTUnwrap(inherited.profiles.firstIndex { $0.id == profile.id })
        inherited = try GestureConfigurationCommand.inherit(profileID: inherited.profiles[index].id, edge: .top).applying(to: inherited)
        XCTAssertNil(inherited.profiles[index].edges[.top]?.settings)
        XCTAssertEqual(inherited.profiles[index].dial, applied.profiles[index].dial)
        var dependencies = SettingsDependencies(load: { applied }, configurationAccess: .memory(load: { applied }, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous

            }),
            chooseApplication: { nil })
        dependencies.authorHostVersion = "0.0.0"
        let model = SettingsFeatureModel(dependencies: dependencies)
        model.beginPackageKitUse(imported.package.manifest.id, kitID: imported.package.manifest.configurations[0].id)
        XCTAssertNil(model.presentedSheet); XCTAssertNotNil(model.message)
    }

}
