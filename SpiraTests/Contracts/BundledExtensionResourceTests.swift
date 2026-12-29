import SpiraExtensionIO
import XCTest
import SpiraExtensionKit

@MainActor final class BundledExtensionResourceTests: XCTestCase {
    private func windowPackage() -> ExtensionPackage {
        OwnedInteractionFixture.windowPackage(id: "org.example.windows", configurationID: "workspace", scope: .applications(bundleIdentifiers: ["org.example.window-app"]))
    }
    private func windowPreset() throws -> PackageConfigurationDefinition {
        let unit = try NativeContentPackage.imported(windowPackage(), locale: "en")
        return unit.application(for: unit.configurations[0])
    }
    private func windowBaseline() -> SpiraConfiguration {
        try! GestureConfigurationCommand.storePackage(windowPackage()).applying(to: .demo)
    }
    private var windowDefinitions: [GestureSourceDefinition] {
        AppPackageResources.initialGestures + (try! GestureSourceAdapter.definitions(from: windowPackage(), locale: "en"))
    }
    func testUnifiedCatalogContainsWindowsAndVolume() throws {
        let catalog = try NativeContentCatalog(configuration: .demo, sources: .app, locale: "en", hostVersion: AuthoringCompatibility.minimumHostVersion)
        XCTAssertEqual(catalog.packages.map(\.id), AppPackageResources.initialPackages.map { $0.manifest.id })
        let windows = try XCTUnwrap(catalog.packages.first)
        XCTAssertEqual(windows.source, .bundled)
        XCTAssertEqual(windows.package.manifest.formatVersion, 17)
        XCTAssertFalse(windows.operations.isEmpty)
        XCTAssertFalse(windows.gestures.isEmpty)
        XCTAssertTrue(windows.configurations.isEmpty)
        XCTAssertTrue(windows.operations.allSatisfy { $0.action.configuration.nativeWindowRequest != nil })
        let copied = try NativeContentPackage.imported(windows.package, locale: "en")
        XCTAssertEqual(copied.source, .imported)
        XCTAssertTrue(copied.operations.allSatisfy { $0.action.builtInName == nil })
        XCTAssertThrowsError(try NativeContentCatalog(bundled: [windows], imported: [windows.package], locale: "en"))
    }
    func testUnmigratedOfflinePackagesAreUnavailableAndOldExampleIsRejected() throws {
        XCTAssertEqual(Set(AppPackageResources.allPackages.map { $0.manifest.id }), ["app.spira.windows", "app.spira.values", "app.spira.shortcuts", "app.spira.finder", "app.spira.starter", "app.spira.safari", "app.spira.resolve", "app.spira.raycast", "com.prizm.caldays", "app.spira.affinity", "app.spira.codex"])
        let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        XCTAssertNoThrow(try ExtensionPackageLoader.load(from: checkout.appendingPathComponent("Packages/SpiraExtensionKit/Examples/CalDays")))
    }
    func testAffinityIsAnOptionalOfflineOfferWithAuthorSourceParity() throws {
        let package = AppPackageResources.affinity
        XCTAssertFalse(AppPackageResources.initialPackages.contains { $0.manifest.id == package.manifest.id })
        let catalog = try NativeContentCatalog(configuration: .demo, sources: .app, locale: "en", hostVersion: AuthoringCompatibility.minimumHostVersion)
        XCTAssertFalse(catalog.packages.contains { $0.id == package.manifest.id })
        XCTAssertEqual(catalog.offers.first { $0.id == package.manifest.id }?.state, .available)
        let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let authored = try ExtensionPackageLoader.load(from: checkout.appendingPathComponent("Packages/SpiraExtensionKit/Examples/AffinityDial"))
        XCTAssertEqual(try package.canonicalContentData(), try authored.canonicalContentData())
        let installed = try GestureConfigurationCommand.storeOffer(package.manifest.id).applying(to: .demo, catalog: {
            try NativeContentCatalog(configuration: $0, sources: .app, locale: "en", hostVersion: AuthoringCompatibility.minimumHostVersion)
        })
        XCTAssertEqual(installed.profiles, SpiraConfiguration.demo.profiles)
        XCTAssertEqual(installed.sourceEntries.first { $0.package.manifest.id == package.manifest.id }?.acquisition, .appResource)
    }
    func testProductCatalogDerivesSelectorsFromWindowPackage() throws {
        let catalog = try NativeContentCatalog(configuration: .demo, sources: .app, locale: "en", hostVersion: AuthoringCompatibility.minimumHostVersion)
        XCTAssertEqual(catalog.packages.map(\.id), AppPackageResources.initialPackages.map { $0.manifest.id })
        XCTAssertEqual(catalog.gestures, catalog.packages.flatMap(\.gestures))
        XCTAssertTrue(catalog.configurations.isEmpty)
        XCTAssertEqual(catalog.gestures.filter(\.isDial).count, 1)
        XCTAssertEqual(Set(catalog.offers.map(\.id)), Set(AppPackageResources.allPackages.map { $0.manifest.id }))
    }

    func testCodexOfferRequiresAcquisitionAndAppliesOnlyToCodex() throws {
        let packageID = "app.spira.codex"
        let bundleID = "com.openai.codex"
        let baseline = SpiraConfiguration.demo
        func catalog(_ configuration: SpiraConfiguration) throws -> NativeContentCatalog {
            try NativeContentCatalog(configuration: configuration, sources: .app, locale: "en",
                                     hostVersion: AuthoringCompatibility.minimumHostVersion)
        }
        let dial = AppPackageResources.gestureReference(packageID: packageID, gestureID: "codex.shortcuts")
        let commandMenu = AppPackageResources.gestureReference(packageID: packageID, gestureID: "codex.command-menu")
        let applyDial = GestureConfigurationCommand.applyGesture(reference: dial, destination: .application(bundleID), placement: .dial)
        let available = try catalog(baseline)
        XCTAssertEqual(available.offers.first { $0.id == packageID }?.state, .available)
        XCTAssertFalse(available.packages.contains { $0.id == packageID })
        XCTAssertThrowsError(try applyDial.applying(to: baseline, catalog: catalog))

        let installed = try GestureConfigurationCommand.storeOffer(packageID).applying(to: baseline, catalog: catalog)
        XCTAssertEqual(installed.profiles, baseline.profiles)
        XCTAssertEqual(installed.sourceEntries.first { $0.package.manifest.id == packageID }?.acquisition, .appResource)
        XCTAssertEqual(try catalog(installed).offers.first { $0.id == packageID }?.state, .installed)
        XCTAssertThrowsError(try GestureConfigurationCommand.applyGesture(reference: dial, destination: .global, placement: .dial)
            .applying(to: installed, catalog: catalog))
        XCTAssertThrowsError(try GestureConfigurationCommand.applyGesture(reference: dial, destination: .application("com.apple.Safari"), placement: .dial)
            .applying(to: installed, catalog: catalog))

        let applied = try ConfigurationPlanner.prepare([
            applyDial,
            .applyGesture(reference: commandMenu, destination: .application(bundleID), placement: .edge(.top))
        ], in: installed, catalog: catalog).candidate
        let profile = try XCTUnwrap(applied.profiles.first { $0.bundleIdentifier == bundleID })
        let appliedDial = try XCTUnwrap(profile.dial)
        XCTAssertEqual(try appliedDial.actionIDs.map { id in
            try XCTUnwrap(appliedDial.localActions.first { $0.id == id }?.origin?.contentID)
        }, ["toggle-terminal", "toggle-bottom-panel", "search-project-files", "toggle-file-tree", "open-code-review"])
        let top = try XCTUnwrap(applied.effectiveGestures(for: profile).first { $0.startRegion == .top })
        XCTAssertEqual(top.localActions.map(\.configuration), [
            .keyboardShortcut(.init(keyCode: 40, modifiers: [.command], display: "⌘K"))
        ])
        XCTAssertEqual(applied.defaultProfile, baseline.defaultProfile)
    }

    func testDeliveryStatesShareSourceVersionAndHostGates() throws {
        var original = AppPackageResources.windows
        original.manifest.id = "org.example.window-delivery"
        var newer = original; newer.manifest.version = "99.0.0"
        XCTAssertEqual(NativePackageOffer(package: original, installed: nil, hostVersion: AuthoringCompatibility.minimumHostVersion).state, .available)
        XCTAssertEqual(NativePackageOffer(package: original, installed: original, hostVersion: AuthoringCompatibility.minimumHostVersion).state, .installed)
        XCTAssertEqual(NativePackageOffer(package: newer, installed: original, hostVersion: AuthoringCompatibility.minimumHostVersion).state, .updateAvailable)
        XCTAssertEqual(NativePackageOffer(package: original, installed: newer, hostVersion: AuthoringCompatibility.minimumHostVersion).state, .newerInstalled)
        XCTAssertFalse(NativePackageOffer(package: original, installed: nil, hostVersion: "1.0.0").state.canReview)
        newer.gestures[0].title["en"] = "Changed without a recipe version bump"
        let blocked = NativePackageOffer(package: newer, installed: original, hostVersion: AuthoringCompatibility.minimumHostVersion)
        XCTAssertEqual(blocked.state, .updateAvailable)
        var sameVersion = original; sameVersion.manifest.title["en"] = "Unversioned change"
        XCTAssertFalse(NativePackageOffer(package: sameVersion, installed: original, hostVersion: AuthoringCompatibility.minimumHostVersion).state.canReview)
        var invalid = original; invalid.manifest.id = ""
        XCTAssertFalse(NativePackageOffer(package: invalid, installed: nil, hostVersion: AuthoringCompatibility.minimumHostVersion).state.canReview)
    }

    func testNativeCatalogAllowsOperationsWithoutKitsOrRecipes() throws {
        let source = AppPackageResources.windows
        let manifest = ExtensionManifest(id: "org.example.operations", title: ["en": "Commands"], guide: ["en": "Choose a window command."], version: "1.0.0", author: "Author", license: "MIT", scope: .universal, operations: Array(source.manifest.operations.prefix(2)))
        let package = ExtensionPackage(manifest: manifest, gestures: [])
        let catalog = try NativeContentCatalog(bundled: [], imported: [package], locale: "en")
        let unit = try XCTUnwrap(catalog.packages.first)
        XCTAssertEqual(unit.operations.count, 2)
        XCTAssertTrue(unit.gestures.isEmpty); XCTAssertTrue(unit.configurations.isEmpty)
        XCTAssertEqual(unit.source, .imported)
    }

    func testDeferredPackagesCannotBeLoadedAndKitsRejectUnknownFields() throws {
        let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for name in ["raycast", "shortcuts", "caldays"] {
            XCTAssertNoThrow(try AppPackageResources.load(from: checkout.appendingPathComponent("Spira/Resources/Extensions/" + name)), name)
        }
        let kit = ExtensionConfiguration(id: "window", title: ["en": "Window"], summary: ["en": "Window"])
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(kit)) as? [String: Any])
        object["runtime"] = true
        XCTAssertThrowsError(try JSONDecoder().decode(ExtensionConfiguration.self, from: JSONSerialization.data(withJSONObject: object)))
    }
    func testAppPresetFirstApplyIsOneOrdinaryConfigurationWithIndependentActions() throws {
        let before = windowBaseline(), preset = try windowPreset()
        let choices = PackageConfigurationPlanner.defaults(for: preset, in: before, destination: .application("org.example.window-app"))
        XCTAssertEqual(choices, .init(edges: [.top], dial: true, destination: .application("org.example.window-app")))
        let after = try PackageConfigurationPlanner.applying(preset, choices: choices, to: before, definitions: windowDefinitions)
        let profile = try XCTUnwrap(after.profiles.first { $0.bundleIdentifier == "org.example.window-app" })
        XCTAssertEqual(Array(after.profiles.dropLast()), before.profiles)
        XCTAssertEqual(profile.gestureBindings.map(\.startRegion), [.top])
        XCTAssertTrue([GestureStartRegion.left, .right, .bottom].allSatisfy { profile.gestureMode(for: $0) == .inherit })
        let top = try XCTUnwrap(after.effectiveGestures(for: profile).first { $0.startRegion == .top })
        XCTAssertEqual(top.authoredOrigin, preset.edges.first?.gesture.origin)
        XCTAssertEqual(top.behaviorContract.route, .stageCommand)
        XCTAssertEqual(top.triggerConfiguration.coverage, .region)
        XCTAssertEqual(top.triggerConfiguration.reference, .fixed)
        let ids = try XCTUnwrap(profile.dial?.actionIDs)
        XCTAssertEqual(ids.count, 2)
        XCTAssertTrue(Set(ids).isDisjoint(with: Set(preset.dialActions.map(\.id))))
        XCTAssertEqual(ids.compactMap { id in after.actions.first { $0.id == id }?.configuration }, preset.dialActions.map(\.configuration))
        XCTAssertEqual(profile.dial?.origin, preset.dialGesture?.origin)
        let encoded = try JSONEncoder().encode(after)
        XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: encoded), after)
        XCTAssertEqual(PackageConfigurationPlanner.defaults(for: preset, in: after, destination: .application("org.example.window-app")), .init(edges: [], dial: false, destination: .application("org.example.window-app")))
        XCTAssertEqual(try PackageConfigurationPlanner.applying(preset, choices: .init(edges: [], dial: false, destination: .application("org.example.window-app")), to: after, definitions: windowDefinitions), after)
    }
    func testAppPresetExplicitDisabledAndEmptyPartsDefaultToKeep() throws {
        let preset = try windowPreset()
        var before = windowBaseline()
        before.profiles.append(.init(id: "resolve-test", bundleIdentifier: "org.example.window-app",
            dial: .init(actionIDs: [], hapticEnabled: false), gestureBindings: [], isEnabled: false,
            isDialEnabled: false, disabledGestureRegions: [.top]))
        XCTAssertEqual(PackageConfigurationPlanner.defaults(for: preset, in: before, destination: .application("org.example.window-app")), .init(edges: [], dial: false, destination: .application("org.example.window-app")))
        XCTAssertEqual(try PackageConfigurationPlanner.applying(preset, choices: .init(edges: [], dial: false, destination: .application("org.example.window-app")), to: before, definitions: windowDefinitions), before)
        let after = try PackageConfigurationPlanner.applying(preset, choices: .init(edges: [.top], dial: true, destination: .application("org.example.window-app")), to: before, definitions: windowDefinitions)
        let profile = try XCTUnwrap(after.profiles.last)
        XCTAssertEqual(profile.id, "resolve-test"); XCTAssertFalse(profile.isEnabled); XCTAssertFalse(profile.isDialEnabled)
        XCTAssertEqual(profile.gestureMode(for: .top), .disabled)
        XCTAssertFalse(after.effectiveGestures(for: profile).first { $0.startRegion == .top }!.isEnabled)
        XCTAssertTrue(after.resolvedGestures(in: profile).isEmpty || !profile.isEnabled)
        XCTAssertEqual(profile.dial?.hapticEnabled, false)
        XCTAssertEqual(profile.dial?.actionIDs.count, 2)
    }
    func testAppPresetSelectiveReplacementPreservesUserEditsOtherEdgesAndActions() throws {
        let preset = try windowPreset(), definitions = windowDefinitions
        var before = try PackageConfigurationPlanner.applying(preset, choices: .init(edges: [.top], dial: true, destination: .application("org.example.window-app")), to: windowBaseline(), definitions: definitions)
        let index = try XCTUnwrap(before.profiles.firstIndex { $0.bundleIdentifier == "org.example.window-app" })
        before.profiles[index].fixtureGesture(0) { $0.armingSeconds = 0.37 }
        before.profiles[index].fixtureDial { $0.hapticEnabled = false }
        var left = before.defaultProfile.gestureBindings.first { $0.startRegion == .left }!
        left.armingSeconds = 0.03; before.profiles[index].storeGesture(left)
        before.fixtureConstructOwners()
        let id = before.profiles[index].dial!.actionIDs[0]
        let actionIndex = try XCTUnwrap(before.actions.firstIndex { $0.id == id })
        before.fixtureAction(actionIndex) { $0.name = "My split" }; before.fixtureAction(actionIndex) { $0.builtInName = nil }
        let topOnly = try PackageConfigurationPlanner.applying(preset, choices: .init(edges: [.top], dial: false, destination: .application("org.example.window-app")), to: before, definitions: definitions)
        XCTAssertEqual(topOnly.profiles[index].dial, before.profiles[index].dial)
        XCTAssertEqual(topOnly.actions.first { $0.id == id }, before.actions[actionIndex])
        let dialOnly = try PackageConfigurationPlanner.applying(preset, choices: .init(edges: [], dial: true, destination: .application("org.example.window-app")), to: before, definitions: definitions)
        XCTAssertEqual(dialOnly.profiles[index].gestureBindings, before.profiles[index].gestureBindings)
        XCTAssertEqual(dialOnly.profiles[index].dial?.hapticEnabled, false)
        XCTAssertEqual(dialOnly.profiles[index].dial?.actionIDs.count, 2)
        XCTAssertFalse(dialOnly.actions.contains { $0.id == id })
        XCTAssertEqual(dialOnly.defaultProfile, before.defaultProfile)
        XCTAssertThrowsError(try PackageConfigurationPlanner.applying(preset, choices: .init(edges: [.left], dial: false, destination: .application("org.example.window-app")), to: before, definitions: definitions))
    }
    func testAppPresetActionIDsNeverCollideWithExistingLocalOwners() throws {
        let preset = try windowPreset()
        var before = windowBaseline()
        var action = preset.dialActions[0]
        action.id = "user.fixture"
        action.name = "User command"; action.builtInName = nil
        action.configuration = .keyboardShortcut(.init(keyCode: 0, modifiers: [], display: "A")); action.scope = .universal; action.origin = nil
        before.profiles[0].storeDial(.init(actionIDs: [action.id], localActions: [action], hapticEnabled: false))
        before.fixtureConstructOwners()
        let after = try PackageConfigurationPlanner.applying(preset, choices: .init(edges: [.top], dial: true, destination: .application("org.example.window-app")), to: before, definitions: windowDefinitions)
        XCTAssertEqual(after.defaultProfile, before.defaultProfile)
        XCTAssertEqual(after.actions.first { $0.id == action.id }, before.actions.first { $0.id == action.id })
        let profile = try XCTUnwrap(after.profiles.first { $0.bundleIdentifier == "org.example.window-app" })
        XCTAssertFalse(profile.dial!.actionIDs.contains(action.id))
        XCTAssertEqual(profile.dial?.hapticEnabled, false)
        try ConfigurationValidator.validate(after)
    }
    func testAppPresetDoesNotEnableAnInheritedDisabledGlobalDial() throws {
        var before = windowBaseline()
        before.profiles[0].setDialEnabled(false)
        let preset = try windowPreset()
        let after = try PackageConfigurationPlanner.applying(preset, choices: .init(edges: [], dial: true, destination: .application("org.example.window-app")), to: before, definitions: windowDefinitions)
        let profile = try XCTUnwrap(after.profiles.first { $0.bundleIdentifier == "org.example.window-app" })
        XCTAssertFalse(after.dialPreview(for: profile).isEnabled)
        XCTAssertFalse(profile.isDialEnabled)
        XCTAssertEqual(after.defaultProfile, before.defaultProfile)
    }
    func testAllKeepDoesNotCreateMissingAppOrUnusedActions() throws {
        let before = windowBaseline()
        let after = try PackageConfigurationPlanner.applying(try windowPreset(), choices: .init(edges: [], dial: false, destination: .application("org.example.window-app")), to: before, definitions: windowDefinitions)
        XCTAssertEqual(after, before)
        XCTAssertEqual(try JSONEncoder().encode(after).count, try JSONEncoder().encode(before).count)
    }
    func testStarterBindingsAndActionsComeFromExactBundledTemplates() throws {
        let definitions = AppPackageResources.initialGestures
        let configuration = try SpiraConfiguration.makeDefaults(definitions: definitions)
        var templateActionIDs: Set<String> = []
        for binding in configuration.defaultProfile.gestureBindings {
            let reference = try XCTUnwrap(binding.authoredOrigin)
            let definition = try XCTUnwrap(definitions.first { $0.matches(origin: reference) })
            let mapping = Dictionary(uniqueKeysWithValues: definition.actions.compactMap { original -> (String, String)? in
                guard let local = configuration.actions.first(where: { binding.referencedActionIDs.contains($0.id) && $0.configuration == original.configuration }) else { return nil }
                return (original.id, local.id)
            })
            XCTAssertEqual(binding.interaction, definition.interaction.remappingActions(mapping).editableCopy)
            for action in definition.actions {
                XCTAssertEqual(configuration.actions.first { $0.id == action.id }, action)
                templateActionIDs.insert(action.id)
            }
        }
        XCTAssertEqual(Set(configuration.actions.filter { $0.id.hasPrefix("window.") || $0.id.hasPrefix("control.") }.map(\.id)), templateActionIDs)
        XCTAssertEqual(Set(configuration.actions.map(\.id)).count, configuration.actions.count)
        try ConfigurationValidator.validate(configuration)
        XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: JSONEncoder().encode(configuration)), configuration)
    }

    func testCleanDefaultsAndOptionalAppDials() throws {
        let defaults = SpiraConfiguration.demo
        XCTAssertEqual(defaults, SpiraConfiguration.demo)
        XCTAssertEqual(defaults.profiles.map(\.id), [AppProfile.defaultID])
        let catalog: (SpiraConfiguration) throws -> NativeContentCatalog = {
            try NativeContentCatalog(configuration: $0, sources: .app, locale: "en", hostVersion: AuthoringCompatibility.minimumHostVersion)
        }
        let initial = try catalog(defaults)
        for (package, bundleID) in [(AppPackageResources.safari, "com.apple.Safari"),
                                    (AppPackageResources.finder, "com.apple.finder")] {
            let packageID = package.manifest.id
            XCTAssertEqual(initial.offers.first { $0.id == packageID }?.state, .available)
            XCTAssertFalse(initial.packages.contains { $0.id == packageID })
            let added = try GestureConfigurationCommand.storeOffer(packageID).applying(to: defaults, catalog: catalog)
            XCTAssertEqual(added.profiles, defaults.profiles)

            let unit = try XCTUnwrap(try catalog(added).packages.first { $0.id == packageID })
            let gesture = try XCTUnwrap(unit.gestures.first { $0.isDial })
            let applied = try GestureConfigurationCommand.applyGesture(
                reference: gesture.reference, destination: .application(bundleID), placement: .dial
            ).applying(to: added, catalog: catalog)
            let profile = try XCTUnwrap(applied.profiles.first { $0.bundleIdentifier == bundleID })
            XCTAssertEqual(applied.profiles, defaults.profiles + [profile])
            XCTAssertEqual(profile.dial?.origin, gesture.origin)
            XCTAssertEqual(try XCTUnwrap(profile.dial).localActions.map(\.configuration), gesture.actions.map(\.configuration))
        }
    }

    func testFormalFinderReplacementRemovesOnlyTheDemonstrationSource() throws {
        var demonstration = AppPackageResources.finder
        demonstration.manifest.id = "com.example.finder-tools"
        demonstration.gestures[0].id = "finder-dial"
        let demonstrationGesture = try XCTUnwrap(GestureSourceAdapter.definitions(from: demonstration, locale: "en").first)
        let catalog: (SpiraConfiguration) throws -> NativeContentCatalog = {
            try NativeContentCatalog(configuration: $0, sources: .app, locale: "en", hostVersion: AuthoringCompatibility.minimumHostVersion)
        }
        let before = try ConfigurationPlanner.prepare([
            .storeOffer("app.spira.finder"),
            .storePackage(demonstration),
            .applyGesture(reference: demonstrationGesture.reference, destination: .application("com.apple.finder"), placement: .dial)
        ], in: .demo, catalog: catalog).candidate
        let source: ControlValue = .object(["packageID": .string("app.spira.finder"),
            "packageVersion": .string(AppPackageResources.finder.manifest.version), "contentHash": .string(try ConfigurationControlMutation.hash(AppPackageResources.finder))])
        let result = try ConfigurationPlanner.prepareBatch(ConfigurationControlMutation.decode([
            .object(["id": .string("formal"), "type": .string("gesture.apply"), "source": source, "gestureID": .string("finder.tools"),
                     "destination": .object(["kind": .string("application"), "bundleIdentifier": .string("com.apple.finder")]), "placement": .object(["kind": .string("dial")]), "existing": .string("replace")]),
            .object(["id": .string("remove-demo"), "type": .string("package.remove"),
                     "packageID": .string("com.example.finder-tools")])
        ]), in: before, hostVersion: AuthoringCompatibility.minimumHostVersion, offers: NativeContentSources.app.offers, catalog: { try ConfigurationControlMutation.catalog($0) }).candidate
        XCTAssertFalse(result.sourcePackages.contains { $0.manifest.id == "com.example.finder-tools" })
        XCTAssertFalse(result.profiles.first { $0.bundleIdentifier == "com.apple.finder" }?.dial?.localActions.contains { $0.origin?.packageID == "com.example.finder-tools" } == true)
        XCTAssertTrue(result.profiles.first { $0.bundleIdentifier == "com.apple.finder" }?.dial?.localActions.allSatisfy { $0.origin?.packageID == "app.spira.finder" } == true)
        XCTAssertEqual(result.profiles.filter { $0.bundleIdentifier != "com.apple.finder" }, before.profiles.filter { $0.bundleIdentifier != "com.apple.finder" })
        XCTAssertEqual(result.profiles.first { $0.bundleIdentifier == "com.apple.finder" }?.edges, before.profiles.first { $0.bundleIdentifier == "com.apple.finder" }?.edges)
        XCTAssertEqual(result.resolvedDial(for: "com.apple.finder").actions.map(\.configuration), SpiraConfiguration.withSampleAppDials.resolvedDial(for: "com.apple.finder").actions.map(\.configuration))
    }

    func testResolveRequiresInstallationAndInstalledContentCanBeAppliedAndRemoved() throws {
        let defaults = SpiraConfiguration.demo
        let catalog: (SpiraConfiguration) throws -> NativeContentCatalog = { try .init(configuration: $0, sources: .app, locale: "en", hostVersion: AuthoringCompatibility.minimumHostVersion) }
        let before = try catalog(defaults)
        XCTAssertFalse(before.packages.contains { $0.id == "app.spira.resolve" })
        XCTAssertFalse(before.gestures.contains { $0.reference.source.packageID == "app.spira.resolve" })
        XCTAssertTrue(before.offers.contains { $0.id == "app.spira.resolve" && $0.state.canReview })
        let installed = try GestureConfigurationCommand.storeOffer("app.spira.resolve").applying(to: defaults, catalog: catalog)
        XCTAssertEqual(installed.profiles, defaults.profiles)
        let unit = try XCTUnwrap(try catalog(installed).packages.first { $0.id == "app.spira.resolve" })
        XCTAssertEqual(unit.source, .bundled)
        let kit = try XCTUnwrap(unit.configurations.first)
        let applied = try ConfigurationPlanner.prepare([.configuration(id: unit.applicationID(for: kit), choices: .init(edges: [.top], dial: false, destination: .application("com.blackmagic-design.DaVinciResolve")), paths: [:])], in: installed, catalog: catalog).candidate
        XCTAssertNotNil(applied.profiles.first { $0.bundleIdentifier == "com.blackmagic-design.DaVinciResolve" })
        XCTAssertEqual(applied.defaultProfile, defaults.defaultProfile)
        let detached = try GestureConfigurationCommand.removePackage(id: unit.id).applying(to: applied, catalog: catalog)
        XCTAssertEqual(detached.profiles, applied.profiles)
        XCTAssertFalse(try catalog(detached).packages.contains { $0.id == unit.id })
        XCTAssertTrue(detached.resolvedGestures(for: "com.blackmagic-design.DaVinciResolve").contains { $0.binding.startRegion == .top && $0.binding.interaction.execution == .shuttle })
    }

    func testStarterRejectsMissingTemplatesRatherThanCreatingCustomFallback() {
        for reference in [AppPackageResources.gestureReference(packageID: "app.spira.windows", gestureID: "split"),
                          AppPackageResources.gestureReference(packageID: "app.spira.windows", gestureID: "size")] {
            let incomplete = AppPackageResources.initialGestures.filter { $0.reference != reference }
            XCTAssertThrowsError(try SpiraConfiguration.makeDefaults(definitions: incomplete)) { error in
                XCTAssertEqual(error as? SpiraConfiguration.DefaultAssemblyError, .missingTemplate(reference))
            }
        }
    }


    func testEveryBundledPackageDeclaresMITAndIncludesItsNotice() throws {
        let root = AppPackageResources.resourceRoot
        let packages = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent("manifest.json").path) }
        XCTAssertEqual(packages.count, AppPackageResources.allPackages.count)
        for directory in packages {
            let package = try ExtensionPackageLoader.load(from: directory)
            XCTAssertEqual(package.manifest.license, "MIT", package.manifest.id)
            let notice = try String(contentsOf: directory.appendingPathComponent("LICENSE"), encoding: .utf8)
            XCTAssertTrue(notice.contains("Permission is hereby granted"), package.manifest.id)
        }
    }

    func testPackagedFoldersMatchCheckedInSourceAndExport() async throws {
        let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for (name, package) in [("windows", AppPackageResources.windows)] {
            let source = checkout.appendingPathComponent("Spira/Resources/Extensions/" + name)
            let bundled = AppPackageResources.resourceRoot.appendingPathComponent(name)
            XCTAssertEqual(try ExtensionPackageLoader.load(from: source), package)
            XCTAssertEqual(try ExtensionPackageLoader.load(from: bundled), package)
            for path in ["manifest.json"] + package.manifest.gestures {
                XCTAssertEqual(try Data(contentsOf: source.appendingPathComponent(path)), try Data(contentsOf: bundled.appendingPathComponent(path)))
            }
        }
    }
    func testOfficialPresentationComesFromJSONInAllSupportedLanguages() throws {
        let package = AppPackageResources.windows
        for language in SpiraLanguagePolicy.supportedIdentifiers {
            let definitions = try GestureSourceAdapter.definitions(from: package, locale: language)
            for (template, definition) in zip(package.gestures, definitions) {
                XCTAssertEqual(definition.icon, template.icon ?? package.manifest.icon ?? .systemSymbol("hand.draw"))
                XCTAssertEqual(definition.displayTitle, template.title[language])
                XCTAssertEqual(definition.externalSummary, template.summary[language])
                XCTAssertTrue(definition.actions.allSatisfy { $0.title?[language]?.isEmpty == false })
            }
        }
    }
    func testWindowStagesCommitOnceOnRealReleaseInBothDirections() throws {
        let configuration = SpiraConfiguration.demo
        let resolved = try XCTUnwrap(configuration.resolvedGestures(for: nil).first { $0.binding.startRegion == .bottom })
        for displacement in [-0.2, 0.2] {
            let session = TrackGestureSession()
            func frame(_ time: Double, _ distance: Double, lift: Bool = false) -> TouchFrame {
                .init(deviceID: 1, time: time, fingers: [.init(id: 1, x: 0.5 + distance, y: 0.01, state: lift ? 5 : 4)])
            }
            _ = session.process(frame(0, 0), candidates: [resolved])
            guard case .selection? = session.process(frame(0.01, displacement)) else { return XCTFail("Expected stage selection") }
            XCTAssertNil(session.process(frame(0.02, displacement)))
            guard case .finished(let action, false)? = session.process(frame(0.03, displacement, lift: true)) else { return XCTFail("Expected one release commit") }
            XCTAssertNotNil(action?.configuration.nativeWindowRequest)
            XCTAssertNil(session.process(frame(0.04, displacement, lift: true)))
        }
    }
    func testBundledLoaderRejectsMissingMalformedAndUnsupportedSource() async throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertThrowsError(try AppPackageResources.load(from: root))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let manifest = root.appendingPathComponent("manifest.json")
        try Data("not JSON".utf8).write(to: manifest)
        XCTAssertThrowsError(try AppPackageResources.load(from: root))
        var package = AppPackageResources.windows
        package.manifest.formatVersion = 99
        let encoder = JSONEncoder()
        try encoder.encode(package.manifest).write(to: manifest)
        for (path, template) in zip(package.manifest.gestures, package.gestures) {
            let file = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(template).write(to: file)
        }
        XCTAssertThrowsError(try AppPackageResources.load(from: root)) { error in
            XCTAssertEqual((error as? ExtensionDiagnostic)?.code, "unsupported_format_version")
        }
    }
}
