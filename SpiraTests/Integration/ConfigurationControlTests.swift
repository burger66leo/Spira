import SpiraControlClient
import XCTest
import Darwin
import SpiraExtensionKit

final class ConfigurationControlTests: XCTestCase {
    @MainActor func testMalformedSVGAndIncompletePaletteRejectBeforeControlWrites() throws {
        let service = try controlServiceFixture()
        let before = service.store.snapshot(), disk = try Data(contentsOf: service.store.fileURL)
        let package = OwnedInteractionFixture.windowPackage(id: "org.example.invalid-svg", configurationID: "layout")
        let base = try JSONDecoder().decode(ControlValue.self, from: JSONEncoder().encode(package))
        for icon in [ControlValue.object(["type":.string("png"),"data":.string(""),"rendering":.string("original")]),
                     .object(["type":.string("svg"),"source":.string("<svg/>")]),
                     .object(["type":.string("svg"),"source":.string(String(repeating:"x",count:131073))])] {
            var value = base.object, manifest = value["manifest"]!.object
            manifest["icon"] = icon; value["manifest"] = .object(manifest)
            let result = try plan([.object(["id":.string("source"),"type":.string("package.import"),"package":.object(value)])],service:service)
            XCTAssertFalse(result.ok)
            XCTAssertEqual(service.store.snapshot(),before); XCTAssertEqual(try Data(contentsOf:service.store.fileURL),disk)
        }
        var value = base.object, manifest = value["manifest"]!.object
        manifest["palette"] = .object(["foreground":.string("#FFFFFF")]); value["manifest"] = .object(manifest)
        XCTAssertFalse(try plan([.object(["id":.string("source"),"type":.string("package.import"),"package":.object(value)])],service:service).ok)
        XCTAssertEqual(try Data(contentsOf:service.store.fileURL),disk)
    }

    @MainActor func testNestedDecodeErrorsExposeSafeRepairPathWithoutInputValues() throws {
        let service = try controlServiceFixture()
        let before = service.store.snapshot()
        let response = try plan([json(#"{"id":"bad","type":"dial.insert","profile":{"id":"default"},"action":{"name":"Test","configuration":{"type":"keyboardShortcut","shortcut":{"keyCode":"private-value","modifiers":[],"display":"Test"}}}}"#)], service: service)
        XCTAssertFalse(response.ok)
        XCTAssertEqual(response.diagnostics.first?.code, "control.invalid_type")
        XCTAssertEqual(response.diagnostics.first?.path, "configuration.shortcut.keyCode")
        XCTAssertFalse(response.diagnostics.first?.message.contains("private-value") ?? true)
        XCTAssertEqual(service.store.snapshot(), before)
    }

    func testUserAppearanceMutationCommandsAndInlineAppearanceAreRejected() throws {
        let retired = [
            #"{"id":"edit","type":"appearance.set","profile":{"id":"default"},"target":{"kind":"dial"},"appearance":{"icon":"star.fill"}}"#,
            #"{"id":"reset","type":"appearance.reset","profile":{"id":"default"},"target":{"kind":"dial"},"fields":["icon"]}"#,
            #"{"id":"new","type":"dial.insert","profile":{"id":"default"},"action":{"name":"Custom","configuration":{"type":"openURL","url":"https://example.com"},"appearance":{"icon":"star.fill"}}}"#
        ]
        for input in retired {
            let value = try JSONDecoder().decode(ControlValue.self, from: Data(input.utf8))
            XCTAssertThrowsError(try ConfigurationControlMutation.decode([value]), input) { error in
                XCTAssertEqual((error as? ControlFailure)?.code,
                    input.contains("dial.insert") ? "control.invalid_fields" : "control.unsupported_operation")
            }
        }
        XCTAssertNil(ControlOperationRegistry.fields["gesture.trigger-defaults"])
        XCTAssertNil(ControlOperationRegistry.fields["appearance.set"])
        XCTAssertNil(ControlOperationRegistry.fields["appearance.reset"])
    }

    func testDecodedBatchUsesTheSamePlannerAndAllocatorAsNativeIntents() throws {
        let wire = try JSONDecoder().decode([ControlValue].self, from: Data(#"[{"id":"new","type":"profile.create","bundleIdentifier":"com.example.Editor"},{"id":"off","type":"gesture.disable","profile":{"local":"new"},"edge":"top"}]"#.utf8))
        let native: [ConfigurationBatchOperation] = [
            .init(id: "new", profile: nil, intent: .profileCreate("com.example.Editor")),
            .init(id: "off", profile: .result("new"), intent: .edge(.top, .disable))
        ]
        func prepare(_ operations: [ConfigurationBatchOperation]) throws -> PreparedConfiguration {
            var counter = 0
            return try ConfigurationPlanner.prepareBatch(operations, in: .demo, hostVersion: AuthoringCompatibility.minimumHostVersion, offers: [],
                catalog: { try ConfigurationControlMutation.catalog($0) }, allocateID: { counter += 1; return "allocated-\(counter)" })
        }
        let app = try prepare(native), cli = try prepare(ConfigurationControlMutation.decode(wire))
        XCTAssertEqual(app.candidate, cli.candidate)
        XCTAssertEqual(app.resolvedIDs, cli.resolvedIDs)
        XCTAssertEqual(cli.resolvedIDs["new"], "allocated-1")
        XCTAssertEqual(cli.candidateRevision, app.candidateRevision)
        XCTAssertFalse(SpiraConfiguration.demo.profiles.contains { $0.bundleIdentifier == "com.example.Editor" })
    }

    func testSourceAddAndRestrictedApplyAreOneCandidateWithIndependentLocalValues() throws {
        let store = try store(), previous = store.snapshot()
        var package = AppPackageResources.windows
        package.manifest.id = "org.example.scoped"; package.manifest.scope = .applications(bundleIdentifiers: ["com.example.Editor"])
        let catalog: (SpiraConfiguration) throws -> NativeContentCatalog = {
            try .init(configuration: $0, sources: .init(offers: []), locale: "en", hostVersion: AuthoringCompatibility.minimumHostVersion)
        }
        let operations: [ConfigurationBatchOperation] = [
            .init(id: "source", profile: nil, intent: .sourceStore(.package(package), updating: false)),
            .init(id: "app", profile: nil, intent: .profileCreate("com.example.Editor")),
            .init(id: "top", profile: nil, intent: .gesture(.result("source"), id: "split", destination: .application("com.example.Editor"), placement: .edge(.top))),
            .init(id: "bottom", profile: nil, intent: .gesture(.result("source"), id: "split", destination: .application("com.example.Editor"), placement: .edge(.bottom)))
        ]
        var allocated = 0
        let prepared = try ConfigurationPlanner.prepareBatch(operations, in: previous, hostVersion: AuthoringCompatibility.minimumHostVersion, offers: [], catalog: catalog,
            allocateID: { allocated += 1; return "local.\(allocated)" })
        XCTAssertEqual(store.snapshot(), previous)
        let profile = try XCTUnwrap(prepared.candidate.profiles.first { $0.bundleIdentifier == "com.example.Editor" })
        let top = try XCTUnwrap(profile.edges[.top]?.settings), bottom = try XCTUnwrap(profile.edges[.bottom]?.settings)
        XCTAssertEqual(top.scope, package.manifest.scope)
        XCTAssertTrue(top.localActions.allSatisfy { $0.scope == package.manifest.scope })
        XCTAssertTrue(Set(top.localActions.map(\.id)).isDisjoint(with: bottom.localActions.map(\.id)))
        let detached = PackageSourceLifecycle.removing(package.manifest.id, from: prepared.candidate)
        let customized = try ConfigurationPlanner.prepare([.customize(profileID: profile.id, edge: .top)], in: detached, catalog: catalog).candidate
        let copied = try XCTUnwrap(customized.profiles.first { $0.id == profile.id }?.edges[.top]?.settings)
        XCTAssertFalse(copied.hasAuthoringConstraints)
        XCTAssertEqual(copied.scope, package.manifest.scope)
        XCTAssertEqual(copied.origin, top.origin)
        let extracted = try XCTUnwrap(customized.extractedAction(try XCTUnwrap(copied.localActions.first?.id)))
        XCTAssertEqual(extracted.scope, package.manifest.scope)
        XCTAssertThrowsError(try customized.settingAction(extracted, at: .init(profileID: AppProfile.defaultID, region: nil, slot: .dial(nil))))
        var invalid = operations
        invalid[2] = .init(id: "top", profile: .existing(AppProfile.defaultID), intent: .gesture(.result("source"), id: "split", destination: .global, placement: .edge(.top)))
        XCTAssertThrowsError(try ConfigurationPlanner.prepareBatch(invalid, in: previous, hostVersion: AuthoringCompatibility.minimumHostVersion, offers: [], catalog: catalog))
        XCTAssertEqual(store.snapshot(), previous)
        XCTAssertEqual(try ConfigurationStore(fileURL: store.fileURL).read().revision, try ConfigurationSnapshot(configuration: previous, loadError: nil).revision)
    }

    func testSlotCopyRetainsTheSourceGestureRestriction() throws {
        var configuration = SpiraConfiguration.withSampleAppDials
        configuration.sourceEntries.append(.init(package: AppPackageResources.raycast, acquisition: .appResource))
        let catalog: (SpiraConfiguration) throws -> NativeContentCatalog = { try ConfigurationControlMutation.catalog($0) }
        let definition = try XCTUnwrap(try catalog(configuration).gestures.first { $0.reference.source.packageID == "app.spira.raycast" })
        configuration = try ConfigurationPlanner.prepare([.applyGesture(reference: definition.reference, destination: .global, placement: .edge(.top))], in: configuration, catalog: catalog).candidate
        var restricted = try InteractionOwnership.copy(XCTUnwrap(configuration.defaultProfile.gestureBindings.first { $0.startRegion == .bottom })).0
        restricted.scope = .applications(bundleIdentifiers: ["com.apple.Safari"])
        restricted.editingPolicy = .unrestricted; restricted.slotBindings = nil
        for i in restricted.localActions.indices {
            restricted.localActions[i].configuration = .raycastCommand("raycast://extensions/raycast/navigation/search-menu-items")
        }
        configuration.profiles[1].storeGesture(restricted)
        let binding = try XCTUnwrap(configuration.defaultProfile.gestureBindings.first { $0.startRegion == .top })
        let slot = try XCTUnwrap(binding.slotBindings?.first)
        let source = try XCTUnwrap(restricted.localActions.first)
        XCTAssertEqual(source.scope, .universal)
        XCTAssertThrowsError(try ConfigurationPlanner.prepare([.bindSlot(profileID: AppProfile.defaultID,
            edge: .top, slotID: slot.id, actionID: source.id)], in: configuration, catalog: catalog))
    }

    private func store() throws -> ConfigurationStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return ConfigurationStore(fileURL: directory.appendingPathComponent("config.json"))
    }

    func testDiffAndRevisionGuardShareNativeValidationAndPersistence() throws {
        let store = try store(), service = GestureConfigurationTestHarness(store: store)
        let read = service.handle(.init(operation: .read))
        XCTAssertTrue(read.success)
        let revision = try XCTUnwrap(read.revision)
        var candidate = store.snapshot()
        candidate.fixtureAction(0) { $0.name = "Renamed locally" }
        let input = try JSONEncoder().encode(candidate)
        let diff = service.handle(.init(operation: .diff, configuration: input))
        XCTAssertTrue(diff.success)
        XCTAssertTrue(diff.changedPaths.contains("/profiles/0/dial/settings/localActions/0/name"))
        XCTAssertNotEqual(store.snapshot(), candidate)
        let missing = service.handle(.init(operation: .apply, configuration: input))
        XCTAssertEqual(missing.diagnostic?.code, "revision_required")
        let applied = service.handle(.init(operation: .apply, configuration: input, expectedRevision: revision))
        XCTAssertTrue(applied.success)
        XCTAssertEqual(store.snapshot(), candidate)
        let stale = service.handle(.init(operation: .apply, configuration: input, expectedRevision: revision))
        XCTAssertEqual(stale.diagnostic?.code, "stale_revision")
        XCTAssertEqual(store.snapshot(), candidate)
        let disk = try JSONDecoder().decode(SpiraConfiguration.self, from: Data(contentsOf: store.fileURL))
        XCTAssertEqual(disk, candidate)
    }

    func testInvalidAndExpiredRequestsDoNotMutateConfiguration() throws {
        let store = try store(), service = GestureConfigurationTestHarness(store: store)
        let original = store.snapshot()
        var candidate = original
        candidate.profiles[0].storeDial(nil)

        let response = service.handle(.init(operation: .apply, configuration: try JSONEncoder().encode(candidate), expectedRevision: "wrong"))
        XCTAssertEqual(response.diagnostic?.code, "configuration_invalid")
        let expired = service.handle(.init(operation: .read, timeout: -1))
        XCTAssertEqual(expired.diagnostic?.code, "request_expired")
        XCTAssertEqual(store.snapshot(), original)
    }

    func testStoreCompareAndSwapRejectsConcurrentSettingsChange() throws {
        let store = try store()
        let original = store.snapshot()
        var concurrent = original
        concurrent.fixtureAction(0) { $0.name = "Settings edit" }
        try store.commit(concurrent, previous: store.snapshot())
        XCTAssertThrowsError(try store.commit(original, previous: original))
        XCTAssertEqual(store.snapshot(), concurrent)
    }

    @MainActor private func controlServiceFixture() throws -> ConfigurationControlService {
        let name = "Spira.ControlTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        let service = ConfigurationControlService(store: try store(), defaults: defaults, version: AuthoringCompatibility.minimumHostVersion)
        return service
    }
    private func json(_ value: String) throws -> ControlValue { try JSONDecoder().decode(ControlValue.self, from: Data(value.utf8)) }
    @MainActor private func plan(_ operations: [ControlValue], service: ConfigurationControlService) throws -> ControlResponse {
        let revision = try service.store.read().revision
        return service.handle(.init(command: "config.plan", arguments: .object(["input": .object(["controlProtocolVersion": .number(Double(ControlProtocol.version)), "baseRevision": .string(revision), "operations": .array(operations)])])))
    }
    @MainActor private func apply(_ plan: ControlResponse, service: ConfigurationControlService, id: String = UUID().uuidString) -> ControlResponse {
        service.handle(.init(id: id, command: "config.apply", arguments: .object(["planID": plan.data["planID"], "expectedRevision": plan.data["baseRevision"]])))
    }
    @MainActor func testRecoveryReplacesRejectedOriginalEvenWhenFallbackHashesMatch() throws {
        let service = try controlServiceFixture()
        let original = Data(#"{"schemaVersion":4,"old":"preserve these exact bytes"}"#.utf8)
        try original.write(to: service.store.fileURL)
        XCTAssertThrowsError(try service.store.reload())
        let revision = try service.store.read().revision
        let disk = try service.store.recoveryRevision()
        let review = service.handle(.init(command: "config.recover", arguments: .object([
            "expectedRevision": .string(revision), "diskRevision": .string(disk)
        ])))
        XCTAssertTrue(review.ok, "\(review.diagnostics)")
        XCTAssertEqual(review.data["baseRevision"], review.data["candidateRevision"])
        XCTAssertEqual(review.data["recoveryDiskRevision"].string, disk)
        XCTAssertEqual(review.data["changedPaths"].array, [.string("")])
        XCTAssertEqual(review.data["changes"].array.first?["before"], .null)
        XCTAssertEqual(try Data(contentsOf: service.store.fileURL), original)
        XCTAssertFalse(FileManager.default.fileExists(atPath: service.store.recoveryBackupDirectory.path))
        let requestID = UUID().uuidString
        let result = apply(review, service: service, id: requestID)
        XCTAssertTrue(result.ok, "\(result.diagnostics)")
        XCTAssertEqual(result.data["outcome"].string, "applied")
        XCTAssertEqual(result.data["recoveryDiskRevision"].string, disk)
        XCTAssertNil(service.store.loadError)
        XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: Data(contentsOf: service.store.fileURL)).schemaVersion, 10)
        let copies = try FileManager.default.contentsOfDirectory(at: service.store.recoveryBackupDirectory, includingPropertiesForKeys: nil)
        let raw = try XCTUnwrap(copies.first { !$0.lastPathComponent.hasSuffix(".metadata.json") })
        XCTAssertEqual(try Data(contentsOf: raw), original)
        let undo = service.handle(.init(command: "config.undo", arguments: .object([
            "requestID": .string(requestID), "expectedRevision": .string(try service.store.read().revision)
        ])))
        XCTAssertEqual(undo.diagnostics.first?.code, "control.undo_conflict")
    }

    @MainActor func testSuccessfulRetryRejectsOldRecoveryDespiteUnchangedHashes() throws {
        let service = try controlServiceFixture()
        let original = try Data(contentsOf: service.store.fileURL)
        // A disk conflict followed by reload can restore availability to the same configuration.
        let bad = Data(#"{"schemaVersion":4}"#.utf8)
        try bad.write(to: service.store.fileURL)
        XCTAssertThrowsError(try service.store.reload())
        try original.write(to: service.store.fileURL)
        let revision = try service.store.read().revision
        let disk = try service.store.recoveryRevision()
        let review = service.handle(.init(command: "config.recover", arguments: .object([
            "expectedRevision": .string(revision), "diskRevision": .string(disk)
        ])))
        XCTAssertTrue(review.ok, "\(review.diagnostics)")
        try service.store.reload(expectedDiskRevision: disk)
        XCTAssertEqual(try service.store.read().revision, revision)
        XCTAssertEqual(try service.store.recoveryRevision(), disk)
        XCTAssertFalse(apply(review, service: service).ok)
        XCTAssertEqual(try Data(contentsOf: service.store.fileURL), original)
        XCTAssertFalse(FileManager.default.fileExists(atPath: service.store.recoveryBackupDirectory.path))
    }

    @MainActor func testDiscoveryAndFirstScopedWriteDoNotAllocateUntilValidCommit() throws {
        let service = try controlServiceFixture(), original = service.store.snapshot()
        let target: ControlValue = .object(["bundleIdentifier": .string("com.example.NewEditor")])
        let query = ControlRequest(command: "gesture.show", arguments: .object(["target": target, "edge": .string("top")]))
        let read = service.handle(query)
        XCTAssertTrue(read.ok)
        XCTAssertEqual(read.data["result"]["current"]["source"].string, "global")
        XCTAssertEqual(read.data["result"]["current"]["routed"]["profileID"].string, AppProfile.defaultID)
        XCTAssertNil(read.data["result"]["current"]["parameters"]["regionCenter"].number)
        XCTAssertNil(read.data["result"]["current"]["parameters"]["isEnabled"].bool)
        XCTAssertEqual(service.store.snapshot(), original)
        let revision = try service.store.read().revision
        func prepare(_ op: ControlValue) -> ControlResponse {
            service.handle(.init(command: "gesture.prepare", arguments: .object(["execution": .string("review"), "target": target, "edge": .string("top"), "expectedRevision": .string(revision), "operation": op])))
        }
        XCTAssertFalse(prepare(.object(["type": .string("patch"), "parameters": .object(["speed": .number(2)])])).ok)
        XCTAssertEqual(service.store.snapshot(), original)
        let inherited = prepare(.object(["type": .string("inherit")]))
        XCTAssertTrue(inherited.ok)
        XCTAssertTrue(apply(inherited, service: service).ok)
        XCTAssertEqual(service.store.snapshot(), original)
        let planned = prepare(.object(["type": .string("patch"), "parameters": .object(["hapticEnabled": .bool(false)])]))
        XCTAssertTrue(planned.ok)
        XCTAssertEqual(service.store.snapshot(), original)
        XCTAssertTrue(apply(planned, service: service).ok)
        let current = service.store.snapshot()
        let profile = try XCTUnwrap(current.profiles.first { $0.bundleIdentifier == "com.example.NewEditor" })
        XCTAssertEqual(profile.edges.count, 1)
        XCTAssertFalse(try XCTUnwrap(profile.edges[.top]?.settings).hapticEnabled)
        XCTAssertEqual(current.defaultProfile, original.defaultProfile)
        XCTAssertEqual(current.profiles.filter { $0.id != profile.id }, original.profiles)
    }

    @MainActor func testControlPlanIsInertAndBatchCommitHasQueryableIdempotentReceipt() throws {
        let service = try controlServiceFixture(); let before = service.store.snapshot()
        let op = try json(#"{"id":"app","type":"profile.create","bundleIdentifier":"com.example.Editor"}"#)
        let p = try plan([op], service: service)
        XCTAssertTrue(p.ok, "\(p.diagnostics)"); XCTAssertEqual(service.store.snapshot(), before)
        let id = UUID().uuidString; let result = apply(p, service: service, id: id)
        XCTAssertTrue(result.ok, "\(result.diagnostics)"); XCTAssertEqual(result.data["outcome"].string, "applied")
        XCTAssertEqual(service.store.snapshot().profiles.count, before.profiles.count + 1)
        let repeated = apply(p, service: service, id: id)
        XCTAssertTrue(repeated.ok); XCTAssertEqual(result.revision, repeated.revision)
        let query = service.handle(.init(command: "request.status", arguments: .object(["requestID": .string(id)])))
        XCTAssertTrue(query.ok); XCTAssertEqual(query.data["requestID"].string, id)
        let conflict = service.handle(.init(id: id, command: "config.apply", arguments: .object(["planID": .string("different"), "expectedRevision": .string("different")])))
        XCTAssertEqual(conflict.diagnostics.first?.code, "control.request_id_conflict")
    }
    @MainActor func testControlInvalidLaterOperationDoesNotCommitEarlierProfile() throws {
        let service = try controlServiceFixture(); let before = service.store.snapshot()
        let p = try plan([json(#"{"id":"app","type":"profile.create","bundleIdentifier":"com.example.Editor"}"#), json(#"{"id":"bad","type":"profile.remove","profile":{"local":"app"}}"#)], service: service)
        XCTAssertFalse(p.ok); XCTAssertEqual(service.store.snapshot(), before)
    }
    @MainActor func testControlPlansRejectConcurrentUIWriteAndExpire() throws {
        let service = try controlServiceFixture()
        let p = try plan([json(#"{"id":"app","type":"profile.create","bundleIdentifier":"com.example.Editor"}"#)], service: service)
        var config = service.store.snapshot(); let previous = config
        config.profiles.append(.init(id: UUID().uuidString, bundleIdentifier: "com.example.Other", dial: nil, gestureBindings: [], isEnabled: true))
        try service.store.commit(config, previous: previous)
        XCTAssertEqual(apply(p, service: service).diagnostics.first?.code, "control.stale_revision")
        service.now = { Date().addingTimeInterval(601) }
        let expired = apply(p, service: service)
        XCTAssertEqual(expired.diagnostics.first?.code, "control.plan_expired")
        XCTAssertEqual(expired.commitState, "not-committed")
        let unknown = service.handle(.init(command: "request.status", arguments: .object(["requestID": .string(UUID().uuidString)])))
        XCTAssertEqual(unknown.diagnostics.first?.code, "control.outcome_unknown")
        XCTAssertEqual(unknown.commitState, "unknown")
    }
    @MainActor func testControlHasFullAccessWithoutPreferencesAndRejectsRetiredScope() throws {
        let service = try controlServiceFixture()
        let status = service.handle(.init(command: "app.status"))
        XCTAssertTrue(status.ok)
        for key in ["read", "write", "sensitiveRead"] { XCTAssertNil(status.data.object[key]) }
        let p = try plan([json(#"{"id":"app","type":"profile.create","bundleIdentifier":"com.example.Editor"}"#)], service: service)
        XCTAssertTrue(p.ok)
        XCTAssertTrue(apply(p, service: service).ok)
        let export = service.handle(.init(command: "config.export", arguments: .object(["purpose": .string("private-backup")])))
        XCTAssertTrue(export.ok)
        let oldPlan = service.handle(.init(command: "config.plan", arguments: .object(["input": .object([
            "controlProtocolVersion": .number(5), "baseRevision": .string(try service.store.read().revision),
            "operations": .array([])
        ])])))
        XCTAssertEqual(oldPlan.diagnostics.first?.code, "control.unsupported_protocol")
        let rejected = service.handle(.init(command: "catalog.list", arguments: .object(["includeSensitive": .bool(true)])))
        XCTAssertEqual(rejected.diagnostics.first?.code, "control.invalid_fields")
        service.stop()
        XCTAssertEqual(service.handle(.init(command: "app.status")).diagnostics.first?.code, "control.unavailable")
    }
    @MainActor func testControlDialReorderPreservesLocalActionOwnershipAndInheritedGlobal() throws {
        let service = try controlServiceFixture(); let global = service.store.snapshot().defaultProfile
        let ops = try [json(#"{"id":"app","type":"profile.create","bundleIdentifier":"com.example.Editor"}"#), json(#"{"id":"dial","type":"dial.reorder","profile":{"local":"app"},"itemIDs":[]}"#)]
        let original = service.store.snapshot().dialConfiguration(for: global).actionIDs
        var reorder = ops[1].object; reorder["itemIDs"] = .array(original.reversed().map(ControlValue.string))
        let p = try plan([ops[0], .object(reorder)], service: service)
        XCTAssertTrue(p.ok, "\(p.diagnostics)")
        XCTAssertTrue(apply(p, service: service).ok)
        XCTAssertEqual(service.store.snapshot().defaultProfile, global)
    }
    @MainActor func testControlUndoRequiresLatestRevisionAndUsesPrivateBackup() throws {
        let service = try controlServiceFixture(); let original = service.store.snapshot()
        let p = try plan([json(#"{"id":"app","type":"profile.create","bundleIdentifier":"com.example.Editor"}"#)], service: service)
        let applied = apply(p, service: service)
        let undo = service.handle(.init(command: "config.undo", arguments: .object(["requestID": .string(applied.requestID), "expectedRevision": .string(try service.store.read().revision)])))
        XCTAssertTrue(undo.ok, "\(undo.diagnostics)"); XCTAssertTrue(apply(undo, service: service).ok)
        XCTAssertEqual(service.store.snapshot(), original)
    }
    @MainActor func testControlPreferencesHaveSeparateRevisionAndCannotEnableTheirOwnAccess() throws {
        let service = try controlServiceFixture(); let configRevision = try service.store.read().revision
        let read = service.handle(.init(command: "preference.list"))
        let set = service.handle(.init(command: "preference.set", arguments: .object(["key": .string("showDock"), "value": .bool(true), "expectedRevision": .string(read.revision!)])))
        XCTAssertTrue(set.ok, "\(set.diagnostics)"); XCTAssertTrue(service.preferences.bool(.showDock))
        XCTAssertEqual(try service.store.read().revision, configRevision)
        let denied = service.handle(.init(command: "preference.set", arguments: .object(["key": .string("agentConfiguration.write.v1"), "value": .bool(true), "expectedRevision": .string(set.revision!)])))
        XCTAssertEqual(denied.diagnostics.first?.code, "control.preference_not_editable")
    }
    @MainActor func testControlSourceReferencesPinContentAndTemplateDoesNotModifyGlobal() throws {
        let service = try controlServiceFixture(); let packages = try ConfigurationControlMutation.catalog(service.store.snapshot()).packages
        let source = try XCTUnwrap(packages.first { !$0.gestures.isEmpty })
        let definition = source.gestures[0]
        let region = GestureStartRegion.edges.first { definition.supports($0) }!
        let ref: ControlValue = .object(["packageID": .string(source.id), "packageVersion": .string(source.package.manifest.version), "contentHash": .string(try ConfigurationControlMutation.hash(source.package))])
        let before = service.store.snapshot().defaultProfile
        let create = try json(#"{"id":"app","type":"profile.create","bundleIdentifier":"com.example.Editor"}"#)
        let set: ControlValue = .object(["id": .string("edge"), "type": .string("gesture.apply"), "destination": .object(["kind": .string("application"), "bundleIdentifier": .string("com.example.Editor")]), "placement": .object(["kind": .string("edge"), "edge": .string(region.rawValue)]), "source": ref, "gestureID": .string(definition.reference.gestureID), "existing": .string("replace")])
        let p = try plan([create, set], service: service)
        XCTAssertTrue(p.ok, "\(p.diagnostics)"); XCTAssertTrue(apply(p, service: service).ok)
        XCTAssertEqual(service.store.snapshot().defaultProfile, before)
        var badRef = ref.object; badRef["contentHash"] = .string("changed")
        XCTAssertThrowsError(try ConfigurationControlMutation.source(.object(badRef), packages: packages))
    }
    @MainActor func testDiscardedPreviewsAndImmediateEditsHaveNoRetainedPlanAndReplayReceipts() throws {
        let service = try controlServiceFixture(), before = try service.store.read()
        let target: ControlValue = .object(["bundleIdentifier": .string("org.example.preview")])
        let operation: ControlValue = .object(["type": .string("disable")])
        var args: [String: ControlValue] = ["target": target, "edge": .string("top"), "operation": operation,
            "expectedRevision": .string(before.revision), "execution": .string("preview")]
        for _ in 0..<24 {
            let preview = service.handle(.init(command: "gesture.prepare", arguments: .object(args)))
            XCTAssertTrue(preview.ok, "\(preview.diagnostics)")
            XCTAssertNil(preview.data["planID"].string)
        }
        XCTAssertEqual(service.store.snapshot(), before.configuration)
        args["execution"] = .string("apply")
        let request = ControlRequest(command: "gesture.prepare", arguments: .object(args))
        let applied = service.handle(request)
        XCTAssertTrue(applied.ok, "\(applied.diagnostics)")
        XCTAssertEqual(applied.commitState, "committed")
        XCTAssertNil(applied.data["planID"].string)
        let ids = service.store.snapshot().actions.map(\.id)
        let replayed = service.handle(request)
        XCTAssertTrue(replayed.ok, "\(replayed.diagnostics)")
        XCTAssertEqual(applied.data, replayed.data)
        XCTAssertEqual(service.store.snapshot().actions.map(\.id), ids)
    }

    @MainActor func testControlUnknownFieldsAndCrossStoreOperationsAreRejected() throws {
        let service = try controlServiceFixture()
        XCTAssertThrowsError(try ControlOperationRegistry.validate(json(#"{"id":"x","type":"profile.create","bundleIdentifier":"com.example.Editor","force":true}"#)))
        XCTAssertThrowsError(try ControlOperationRegistry.validate(json(#"{"id":"x","type":"preference.set","key":"showDock","value":true}"#)))
        let result = service.handle(.init(command: "app.status", arguments: .object(["force": .bool(true)])))
        XCTAssertFalse(result.ok)
    }

    @MainActor private func bundledCLIFixture() throws -> BundledCLIFixture {
        let service = try controlServiceFixture()
        let directory = service.store.fileURL.deletingLastPathComponent()
        let app = directory.appendingPathComponent("Spira.app")
        let helper = app.appendingPathComponent("Contents/Helpers/spira")
        let owner = app.appendingPathComponent("Contents/MacOS/Spira")
        let products = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        let builtCLI = products.appendingPathComponent("Spira.app/Contents/Helpers/spira")
        XCTAssertTrue(FileManager.default.fileExists(atPath: builtCLI.path), "Handoff must build the real bundled CLI before integration tests")
        try FileManager.default.createDirectory(at: helper.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: owner.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: builtCLI, to: helper)
        try FileManager.default.createSymbolicLink(atPath: owner.path, withDestinationPath: XCTUnwrap(ControlSocket.executable(getpid())))
        let info = ["CFBundleIdentifier": "tw.com.prizm.spira", "CFBundleShortVersionString": AuthoringCompatibility.minimumHostVersion, "CFBundleVersion": "11"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: app.appendingPathComponent("Contents/Info.plist"))
        let listener = try ControlSocketListener(appPath: app.path) { request in
            DispatchQueue.main.sync { MainActor.assumeIsolated {
                if request.command == "app.resolve" {
                    return (try? service.resolveApplication(request, identities: [.init(name: "Fixture Resolve", bundleIdentifier: "com.blackmagic-design.DaVinciResolve"),
                    .init(name: "Fixture Browser", bundleIdentifier: "org.example.FixtureBrowser"),
                    .init(name: "Codex", bundleIdentifier: "com.openai.codex")])) ?? service.handle(request)
                }
                return service.handle(request)
            } }
        }
        return .init(service: service, directory: directory, app: app, helper: helper, products: products, listener: listener)
    }

    private struct BundledCLIFixture {
        let service: ConfigurationControlService
        let directory: URL
        let app: URL
        let helper: URL
        let products: URL
        let listener: ControlSocketListener

        func run(_ args: [String], expectedStatus: Int32 = 0) async throws -> ControlValue {
            let helper = helper
            return try await Task.detached {
                let process = Process(); process.executableURL = helper; process.arguments = args + ["--json"]; process.standardInput = FileHandle.nullDevice
                let pipe = Pipe(); process.standardOutput = pipe; process.standardError = Pipe()
                try process.run(); let data = pipe.fileHandleForReading.readDataToEndOfFile(); process.waitUntilExit()
                let value: ControlValue
                do { value = try JSONDecoder().decode(ControlValue.self, from: data) }
                catch { throw ControlFailure("test.cli_decode", message: "Arguments: \(args.joined(separator: " ")): \(error). Output: \(String(decoding: data, as: UTF8.self).prefix(2000))") }
                guard process.terminationStatus == expectedStatus else { throw ControlFailure("test.cli_failed", message: String(decoding: data, as: UTF8.self)) }
                return value
            }.value
        }
    }

    @MainActor func testBundledCLIRejectsPrivateBackupWhenConfigurationFailedToLoad() async throws {
        let fixture = try bundledCLIFixture()
        defer { fixture.listener.stop() }
        let original = Data(#"{"schemaVersion":4,"old":"preserve these exact bytes"}"#.utf8)
        try original.write(to: fixture.service.store.fileURL)
        XCTAssertThrowsError(try fixture.service.store.reload())
        let output = fixture.directory.appendingPathComponent("backup.json")

        let response = try await fixture.run(
            ["config", "export", "--purpose", "private-backup", "--output", output.path], expectedStatus: 1)
        XCTAssertEqual(response["diagnostics"].array.first?["code"].string, "control.configuration_unavailable")
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        XCTAssertEqual(try Data(contentsOf: fixture.service.store.fileURL), original)
    }

    @MainActor func testBundledCLIAddsAndAppliesCodexDialInTwoWrites() async throws {
        let fixture = try bundledCLIFixture()
        defer { fixture.listener.stop() }
        let service = fixture.service
        func run(_ arguments: [String], expectedStatus: Int32 = 0) async throws -> ControlValue {
            try await fixture.run(arguments, expectedStatus: expectedStatus)
        }
        let beforeDiscovery = service.store.snapshot()
        let offers = try await run(["package", "available"])
        XCTAssertTrue(offers["data"]["items"].array.contains { $0["id"].string == "app.spira.codex" && $0["state"].string == "available" })
        let added = try await run(["package", "import", "--offer-id", "app.spira.codex",
            "--expected-revision", XCTUnwrap(offers["revision"].string), "--apply", "--request-id", UUID().uuidString])
        XCTAssertEqual(added["commitState"].string, "committed")
        let withCodexSource = service.store.snapshot()
        XCTAssertEqual(withCodexSource.profiles, beforeDiscovery.profiles)
        let codexDial = ["gesture", "apply", "--package-id", "app.spira.codex", "--gesture-id", "codex.shortcuts",
                        "--app", "com.openai.codex", "--dial"]
        let codexPreview = try await run(codexDial + ["--preview"])
        XCTAssertEqual(codexPreview["status"].string, "preview")
        XCTAssertEqual(service.store.snapshot(), withCodexSource)
        let codexApplied = try await run(codexDial)
        XCTAssertEqual(codexApplied["commitState"].string, "committed")
        let codex = try XCTUnwrap(service.store.snapshot().profiles.first { $0.bundleIdentifier == "com.openai.codex" })
        let codexSource = try await run(["package", "describe", "--id", "app.spira.codex"])
        XCTAssertTrue(codexSource["data"]["relatedSettings"].array.contains {
            $0["profileID"].string == codex.id && $0["location"].string == "dial"
        })
        let savedDial = try await run(["dial", "describe", "--profile", codex.id])
        XCTAssertEqual(savedDial["data"]["operations"].array.compactMap { $0["origin"]["contentID"].string },
                       ["toggle-terminal", "toggle-bottom-panel", "search-project-files", "toggle-file-tree", "open-code-review"])
    }

    @MainActor func testBundledControlCLIPlansAppliesAndReadsBackThroughIsolatedSocket() async throws {
        let fixture = try bundledCLIFixture()
        defer { fixture.listener.stop() }
        let service = fixture.service
        func run(_ arguments: [String], expectedStatus: Int32 = 0) async throws -> ControlValue {
            try await fixture.run(arguments, expectedStatus: expectedStatus)
        }
        let directory = fixture.directory
        let app = fixture.app
        let products = fixture.products
        let beforeDiscovery = service.store.snapshot()
        let capabilities = try await run(["app", "capabilities"])
        XCTAssertTrue(capabilities["data"]["commands"].array.allSatisfy { $0["invocation"].string == "controlProtocol" })
        XCTAssertTrue(capabilities["data"]["operations"].array.allSatisfy { $0["invocation"].string == "batchOperation" })
        let parameters = try await run(["gesture", "parameters", "--mode", "staged"])
        XCTAssertTrue(parameters["ok"].bool == true)
        let described = try await run(["gesture", "show", "--global", "--edge", "top"])
        XCTAssertEqual(described["protocolVersion"].number, Double(ControlProtocol.cliVersion))
        let tuningFile = directory.appendingPathComponent("tuning.json")
        let tuningRevision = try service.store.read().revision
        let tuningBatch: ControlValue = .object(["controlProtocolVersion": .number(Double(ControlProtocol.version)), "baseRevision": .string(tuningRevision),
            "operations": .array([try json(#"{"id":"tune","type":"gesture.tune","profile":{"id":"default"},"edge":"top","parameters":{"armingSeconds":0.2}}"#)])])
        try JSONEncoder().encode(tuningBatch).write(to: tuningFile)
        let tuningPlan = try await run(["config", "plan", "--input", tuningFile.path])
        XCTAssertNotNil(tuningPlan["data"]["planID"].string)
        XCTAssertEqual(service.store.snapshot(), beforeDiscovery)
        let status = try await run(["app", "status"])
        XCTAssertEqual(status["cliIdentity"]["status"].string, "unavailable")
        XCTAssertEqual(status["host"]["buildIdentity"]["status"].string, "unavailable")
        let identitySource = products.appendingPathComponent("Spira.app/Contents/Resources/SpiraBuildIdentity.json")
        let identityDestination = app.appendingPathComponent("Contents/Resources/SpiraBuildIdentity.json")
        try FileManager.default.createDirectory(at: identityDestination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: identitySource, to: identityDestination)
        let bundledStatus = try await run(["app", "status"])
        XCTAssertEqual(bundledStatus["cliIdentity"]["status"].string, "available")
        XCTAssertEqual(bundledStatus["cliIdentity"]["target"].string, "Spira")
        XCTAssertEqual(bundledStatus["host"]["buildIdentity"]["status"].string, "unavailable")
        let dailyStatus = try await run(["gesture", "list", "--global"])
        XCTAssertEqual(dailyStatus["host"]["buildIdentity"]["status"].string, "unavailable")
        XCTAssertEqual(dailyStatus["cliIdentity"], bundledStatus["cliIdentity"])
        XCTAssertEqual(status["cliProtocolVersion"].number, Double(ControlProtocol.cliVersion))
        let retiredScope = try await run(["catalog", "list", "--include-sensitive"], expectedStatus: 2)
        XCTAssertFalse(retiredScope["ok"].bool ?? true)
        let revision = try XCTUnwrap(status["revision"].string)
        let file = directory.appendingPathComponent("changes.json")
        let input: ControlValue = .object(["controlProtocolVersion": .number(Double(ControlProtocol.version)), "baseRevision": .string(revision), "operations": .array([try json(#"{"id":"app","type":"profile.create","bundleIdentifier":"com.example.ControlCLI"}"#)])])
        try JSONEncoder().encode(input).write(to: file)
        let planned = try await run(["config", "plan", "--input", file.path])
        XCTAssertFalse(service.store.snapshot().profiles.contains { $0.bundleIdentifier == "com.example.ControlCLI" })
        let id = UUID().uuidString
        let applied = try await run(["config", "apply", "--plan", XCTUnwrap(planned["data"]["planID"].string), "--expected-revision", revision, "--request-id", id])
        XCTAssertEqual(applied["data"]["outcome"].string, "applied")
        let profiles = try await run(["profile", "list"])
        XCTAssertTrue(profiles["data"]["items"].array.contains { $0["bundleIdentifier"].string == "com.example.ControlCLI" })
        let receipt = try await run(["request", "status", id])
        XCTAssertEqual(receipt["current"]["data"]["requestID"].string, id)
        XCTAssertEqual(receipt["commitState"], applied["commitState"])
        XCTAssertEqual(receipt["revision"], applied["revision"])
        XCTAssertEqual(receipt["responseProfile"].string, "receipt")
        let sizePreview = try await run(["gesture", "set", "--global", "--edge", "top",
                                        "--region-depth", "0.12", "--region-span", "0.25", "--preview"])
        XCTAssertEqual(sizePreview["status"].string, "preview")
        XCTAssertEqual(sizePreview["candidate"]["parameters"]["regionDepth"].number, 0.12)
        XCTAssertEqual(sizePreview["candidate"]["parameters"]["regionSpan"].number, 0.25)
        XCTAssertEqual(try service.store.read().revision, applied["revision"].string)
        let hapticPlan = try await run(["dial", "haptic", "--profile", "default", "--enabled", "false", "--expected-revision", XCTUnwrap(applied["revision"].string)])
        XCTAssertNotNil(hapticPlan["data"]["planID"].string)
        let preferenceID = UUID().uuidString
        let preferenceRead = try await run(["preference", "get", "--key", "showDock"])
        let preferenceWrite = try await run(["preference", "reset", "--key", "showDock", "--expected-revision", XCTUnwrap(preferenceRead["revision"].string), "--request-id", preferenceID])
        let preferenceReceipt = try await run(["request", "status", preferenceID])
        XCTAssertEqual(preferenceReceipt["commitState"], preferenceWrite["commitState"])
        XCTAssertEqual(preferenceReceipt["revision"], preferenceWrite["revision"])
        let originalGlobal = service.store.snapshot().defaultProfile
        let summaries = try await run(["gesture", "list"])
        XCTAssertEqual(summaries["protocolVersion"].number, Double(ControlProtocol.cliVersion))
        XCTAssertFalse(summaries["current"]["items"].array.isEmpty)
        let appTarget = ["--app", "Fixture Resolve", "--edge", "top"]
        _ = try await run(["gesture", "set"] + appTarget + ["--template", "app.spira.resolve/shuttle"], expectedStatus: 2)
        let resolveSource = try plan([try json(#"{"id":"resolve-source","type":"package.import","offerID":"app.spira.resolve"}"#)], service: service)
        XCTAssertTrue(apply(resolveSource, service: service).ok)
        let installed = try await run(["gesture", "apply"] + appTarget + ["--package-id", "app.spira.resolve", "--gesture-id", "shuttle"])
        XCTAssertEqual(installed["status"].string, "applied")
        XCTAssertEqual(installed["responseProfile"].string, "sourceApplication")
        let sourceReceipt = try await run(["request", "status", XCTUnwrap(installed["requestID"].string)])
        XCTAssertEqual(sourceReceipt["commitState"], installed["commitState"])
        XCTAssertEqual(sourceReceipt["revision"], installed["revision"])
        let beforePreview = service.store.snapshot()
        let preview = try await run(["gesture", "set"] + appTarget + ["--speed", "1.5", "--preview"])
        XCTAssertEqual(preview["status"].string, "preview")
        XCTAssertEqual(preview["candidate"]["parameters"]["speed"].number, 1.5)
        XCTAssertEqual(service.store.snapshot(), beforePreview)
        let tuned = try await run(["gesture", "set"] + appTarget + ["--speed", "1.5"])
        XCTAssertEqual(tuned["current"]["parameters"]["speed"].number, 1.5)
        let tunedReceipt = try await run(["request", "status", XCTUnwrap(tuned["requestID"].string)])
        XCTAssertEqual(tunedReceipt["current"]["parameters"]["speed"].number, 1.5)
        XCTAssertEqual(tunedReceipt["commitState"], tuned["commitState"])
        XCTAssertEqual(tunedReceipt["revision"], tuned["revision"])
        let disabled = try await run(["gesture", "disable"] + appTarget)
        XCTAssertEqual(disabled["current"]["overrideMode"].string, "disabled")
        let enabled = try await run(["gesture", "enable"] + appTarget)
        XCTAssertEqual(enabled["current"]["parameters"]["speed"].number, 1.5)
        let reset = try await run(["gesture", "apply"] + appTarget + ["--package-id", "app.spira.resolve", "--gesture-id", "shuttle"])
        XCTAssertEqual(reset["status"].string, reset["outcome"].string == "noop" ? "unchanged" : "applied")
        let resetState = try await run(["gesture", "show"] + appTarget)
        XCTAssertEqual(resetState["current"]["parameters"]["speed"].number, 1.5)
        let resetInput = try await run(["gesture", "set"] + appTarget + ["--arming-seconds", "0.27", "--speed", "2.2", "--neutral-distance", "0.10"])
        XCTAssertEqual(resetInput["current"]["parameters"]["speed"].number, 2.2)
        XCTAssertEqual(resetInput["current"]["parameters"]["neutralDistance"].number, 0.1)
        XCTAssertEqual(resetInput["current"]["parameters"]["armingSeconds"].number, 0.27)
        let inherited = try await run(["gesture", "inherit"] + appTarget)
        XCTAssertEqual(inherited["current"]["source"].string, "global")
        let repeated = try await run(["gesture", "inherit"] + appTarget)
        XCTAssertEqual(repeated["status"].string, "unchanged")
        XCTAssertEqual(service.store.snapshot().defaultProfile, originalGlobal)
    }

    @MainActor func testBundledAuthorCLIAndSavedSourceLifecycle() async throws {
        let fixture = try bundledCLIFixture()
        defer { fixture.listener.stop() }
        let service = fixture.service
        let directory = fixture.directory
        let app = fixture.app
        let products = fixture.products
        func run(_ arguments: [String], expectedStatus: Int32 = 0) async throws -> ControlValue {
            try await fixture.run(arguments, expectedStatus: expectedStatus)
        }
        // Exercise the source facade against the same host planner and isolated writer.
        let resources = app.appendingPathComponent("Contents/Resources/CLI")
        try FileManager.default.createDirectory(at: resources.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: products.appendingPathComponent("Spira.app/Contents/Resources/CLI"), to: resources)
        let source = directory.appendingPathComponent("author-source")
        let packed = directory.appendingPathComponent("author-package.json")
        _ = try await run(["extension", "init", source.path, "--name", "SVG Window Halves", "--id", "org.example.cli-lifecycle",
            "--author", "Acceptance Fixture", "--license", "MIT", "--universal", "--with-configuration", "--non-interactive"])
        _ = try await run(["extension", "set-icon", source.path, "--target", "package", "--symbol", "macwindow"])
        _ = try await run(["extension", "pack", source.path, "--output", packed.path])
        var package = try JSONDecoder().decode(ExtensionPackage.self, from: Data(contentsOf: packed))
        let oldSVG = try ExtensionSVGIcon(source: #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M0 0L24 0L24 24Z"/></svg>"#)
        package.manifest.icon = .svg(oldSVG)
        package.manifest.palette = try .init(foreground: .init("#FFFFFF"), background: .init("#503080"))
        func saveSource(updating: Bool) async throws {
            try JSONEncoder().encode(package.manifest).write(to: source.appendingPathComponent("manifest.json"))
            if case .svg(let svg)? = package.manifest.icon {
                let file = directory.appendingPathComponent("author-icon.svg")
                try Data(svg.source.utf8).write(to: file)
                _ = try await run(["extension", "set-icon", source.path, "--target", "package", "--file", file.path])
            }
            _ = try await run(["extension", "validate", source.path])
            _ = try await run(["extension", "pack", source.path, "--output", packed.path])
            package = try JSONDecoder().decode(ExtensionPackage.self, from: Data(contentsOf: packed))
            let status = try await run(["app", "status"])
            let revision = try XCTUnwrap(status["revision"].string)
            let review = try await run(["package", updating ? "update" : "import", "--package", packed.path, "--expected-revision", revision])
            _ = try await run(["config", "apply", "--plan", XCTUnwrap(review["data"]["planID"].string), "--expected-revision", revision, "--request-id", UUID().uuidString])
        }
        try await saveSource(updating: false)
        let globalSource = ["--package-id", package.manifest.id, "--gesture-id", "window-halves", "--global", "--edge", "top"]
        let beforeSourcePreview = service.store.snapshot()
        let beforePreviewBytes = try Data(contentsOf: service.store.fileURL)
        _ = try await run(["gesture", "apply"] + globalSource + ["--preview"])
        let appSource = ["--package-id", package.manifest.id, "--gesture-id", "window-halves", "--app", "Fixture Browser", "--edge", "bottom"]
        _ = try await run(["gesture", "apply"] + appSource + ["--preview"])
        XCTAssertEqual(service.store.snapshot(), beforeSourcePreview)
        XCTAssertEqual(try Data(contentsOf: service.store.fileURL), beforePreviewBytes)
        XCTAssertFalse(service.store.snapshot().profiles.contains { $0.bundleIdentifier == "org.example.FixtureBrowser" })
        _ = try await run(["gesture", "apply"] + globalSource)
        _ = try await run(["gesture", "apply"] + appSource)
        XCTAssertTrue(service.store.snapshot().profiles.contains { $0.bundleIdentifier == "org.example.FixtureBrowser" })
        let beforeUpdate = service.store.snapshot().profiles
        package.manifest.version = "1.1.0"
        let adoptedSVG = try ExtensionSVGIcon(source: oldSVG.source.replacingOccurrences(of:"24 24",with:"32 32"))
        package.manifest.icon = .svg(adoptedSVG)
        package.manifest.palette = try .init(foreground: .init("#FFFFFF"), background: .init("#204060"))
        try await saveSource(updating: true)
        XCTAssertEqual(service.store.snapshot().profiles, beforeUpdate)
        let partsFile = directory.appendingPathComponent("parts.json")
        try Data("{bad".utf8).write(to: partsFile)
        let invalidParts = try await run(["package", "apply-configuration", "--package-id", package.manifest.id, "--configuration-id", "workspace", "--parts", partsFile.path, "--global"], expectedStatus: 2)
        XCTAssertEqual(invalidParts["error"]["code"].string, "cli.invalid_json")
        XCTAssertEqual(invalidParts["error"]["path"].string, "--parts")
        XCTAssertNotEqual(invalidParts["commitState"].string, "unknown")
        try Data(#"{"top":"replace"}"#.utf8).write(to: partsFile)
        _ = try await run(["package", "apply-configuration", "--package-id", package.manifest.id, "--configuration-id", "workspace", "--parts", partsFile.path, "--global"])
        let adopted = service.store.snapshot()
        XCTAssertEqual(adopted.defaultProfile.edges[.top]?.settings?.appearance.icon, .svg(adoptedSVG))
        XCTAssertEqual(adopted.defaultProfile.edges[.top]?.settings?.appearance.palette, package.manifest.palette)
        XCTAssertEqual(adopted.defaultProfile.dialOverride, beforeUpdate.first { $0.id == AppProfile.defaultID }?.dialOverride)
        XCTAssertEqual(adopted.profiles.filter { !$0.isDefault }, beforeUpdate.filter { !$0.isDefault })
        let removalStatus = try await run(["app", "status"])
        let removalRevision = try XCTUnwrap(removalStatus["revision"].string)
        let removalInput: ControlValue = .object(["controlProtocolVersion": .number(Double(ControlProtocol.version)), "baseRevision": .string(removalRevision),
            "operations": .array([.object(["id": .string("remove"), "type": .string("package.remove"), "packageID": .string(package.manifest.id)])])])
        let removalFile = directory.appendingPathComponent("source-removal.json")
        try JSONEncoder().encode(removalInput).write(to: removalFile)
        let removal = try await run(["config", "plan", "--input", removalFile.path])
        _ = try await run(["config", "apply", "--plan", XCTUnwrap(removal["data"]["planID"].string), "--expected-revision", removalRevision, "--request-id", UUID().uuidString])
        XCTAssertEqual(service.store.snapshot().profiles, adopted.profiles)
        let oldGrammar = try await run(["gesture", "reset", "--global", "--edge", "top"], expectedStatus: 2)
        XCTAssertEqual(oldGrammar["status"].string, "failed")
    }

    @MainActor func testBundledCLIConfirmsTTYRejectsStaleConsentAndLeavesDeclinesInert() async throws {
        let service = try controlServiceFixture()
        let directory = service.store.fileURL.deletingLastPathComponent()
        let app = directory.appendingPathComponent("Spira.app")
        let helper = app.appendingPathComponent("Contents/Helpers/spira")
        let owner = app.appendingPathComponent("Contents/MacOS/Spira")
        let products = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: helper.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: owner.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: products.appendingPathComponent("Spira.app/Contents/Helpers/spira"), to: helper)
        try FileManager.default.createSymbolicLink(atPath: owner.path, withDestinationPath: XCTUnwrap(ControlSocket.executable(getpid())))
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "tw.com.prizm.spira", "CFBundleShortVersionString": AuthoringCompatibility.minimumHostVersion, "CFBundleVersion": "11"], format: .xml, options: 0).write(to: app.appendingPathComponent("Contents/Info.plist"))
        let listener = try ControlSocketListener(appPath: app.path) { request in
            DispatchQueue.main.sync { MainActor.assumeIsolated { service.handle(request) } }
        }
        defer { listener.stop() }
        func runTTY(answer: String, changeWhileWaiting: Bool = false) async throws -> (Int32, ControlValue, String) {
            try await Task.detached {
                var master: Int32 = 0, slave: Int32 = 0
                guard openpty(&master, &slave, nil, nil, nil) == 0 else { throw POSIXError(.EIO) }
                defer { close(master) }
                let terminal = FileHandle(fileDescriptor: slave, closeOnDealloc: true)
                let process = Process(); process.executableURL = helper
                let termination = CLIProcessExit()
                process.terminationHandler = { termination.complete($0.terminationStatus) }
                process.arguments = ["gesture", "set", "--global", "--edge", "top", "--haptic-enabled", "false", "--json"]
                process.standardInput = terminal; process.standardError = terminal
                let output = Pipe(); process.standardOutput = output
                try process.run(); try terminal.close()
                var prompt = Data(); let deadline = Date().addingTimeInterval(5)
                while Date() < deadline {
                    var descriptor = pollfd(fd: master, events: Int16(POLLIN), revents: 0)
                    guard poll(&descriptor, 1, 100) > 0 else { continue }
                    var bytes = [UInt8](repeating: 0, count: 4096)
                    let count = read(master, &bytes, bytes.count)
                    if count <= 0 { break }
                    prompt.append(contentsOf: bytes.prefix(count))
                    if String(decoding: prompt, as: UTF8.self).contains("Apply these changes?") { break }
                }
                guard String(decoding: prompt, as: UTF8.self).contains("Apply these changes?") else {
                    kill(process.processIdentifier, SIGKILL)
                    _ = await termination.value()
                    throw ControlFailure("test.no_prompt", message: String(decoding: prompt, as: UTF8.self))
                }
                if changeWhileWaiting {
                    try await MainActor.run {
                        let previous = service.store.snapshot()
                        var changed = previous
                        changed.profiles[0].fixtureGesture(0) { $0.triggerSize = .init(depth: 0.1, length: 0.3) }
                        try service.store.commit(changed, previous: previous)
                    }
                }
                let bytes = Array(answer.utf8); _ = bytes.withUnsafeBytes { write(master, $0.baseAddress, $0.count) }
                var data = Data()
                let outputDeadline = Date().addingTimeInterval(6)
                var ended = false
                while Date() < outputDeadline {
                    var descriptor = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN | POLLHUP), revents: 0)
                    guard poll(&descriptor, 1, 100) > 0 else { continue }
                    var buffer = [UInt8](repeating: 0, count: 8192)
                    let count = read(descriptor.fd, &buffer, buffer.count)
                    if count <= 0 { ended = true; break }
                    data.append(contentsOf: buffer.prefix(count))
                }
                guard ended else {
                    kill(process.processIdentifier, SIGKILL)
                    _ = await termination.value()
                    throw ControlFailure("test.cli_output_timeout", message: "PTY answer=\(answer), prompt=\(String(decoding: prompt, as: UTF8.self)), stdout=\(String(decoding: data, as: UTF8.self))")
                }
                let exitStatus = await termination.value()
                return (exitStatus, try JSONDecoder().decode(ControlValue.self, from: data), String(decoding: prompt, as: UTF8.self))
            }.value
        }
        let before = service.store.snapshot()
        let declined = try await runTTY(answer: "n\n")
        XCTAssertEqual(declined.0, 3); XCTAssertEqual(declined.1["status"].string, "cancelled")
        XCTAssertTrue(declined.2.contains("hapticEnabled")); XCTAssertEqual(service.store.snapshot(), before)
        let stale = try await runTTY(answer: "y\n", changeWhileWaiting: true)
        XCTAssertEqual(stale.0, 1); XCTAssertEqual(stale.1["status"].string, "failed")
        XCTAssertTrue(service.store.snapshot().effectiveGestures(for: service.store.snapshot().defaultProfile).first { $0.startRegion == .top }!.hapticEnabled)
        let accepted = try await runTTY(answer: "y\n")
        XCTAssertEqual(accepted.0, 0); XCTAssertEqual(accepted.1["status"].string, "applied")
        XCTAssertFalse(service.store.snapshot().effectiveGestures(for: service.store.snapshot().defaultProfile).first { $0.startRegion == .top }!.hapticEnabled)
    }

    @MainActor func testControlConfiguresDialActionsAndRejectsDeferredScalarEdges() throws {
        let configurations: [ActionConfiguration] = [
            .keyboardShortcut(.init(keyCode: 0, modifiers: [.command], display: "Command-A")),
            .launchApplication(bundleIdentifier: "com.apple.finder"), .openURL("https://example.com"),
            .localCommand(executable: "/usr/bin/printf", arguments: ["%s", "literal argument"], requiredFiles: []),
            .macOSShortcut("Example Shortcut"), .raycastCommand("raycast://extensions/example/tool/run"),
            .windowCommand(.leftHalf), .windowLayout(.init(width: 0.5, height: 1)), .volume, .brightness,
            .shellCommand(command: "printf should-not-run", workingDirectory: nil), .appleScript("return 1")
        ]
        XCTAssertEqual(Set(configurations.map(\.type)), Set(ActionKind.allCases))
        for configuration in configurations {
            let service = try controlServiceFixture()
            let create = try json(#"{"id":"app","type":"profile.create","bundleIdentifier":"com.example.Parity"}"#)
            let action: ControlValue = .object(["name": .string("Parity operation"), "configuration": try .value(configuration)])
            var operations = [create]
            if configuration.type == .volume || configuration.type == .brightness {
                operations.append(.object(["id": .string("structure"), "type": .string("gesture.replace"), "profile": .object(["local": .string("app")]), "edge": .string("bottom"), "existing": .string("replace"), "interaction": try .value(InteractionDefinition.continuous(.init(actionID: nil))), "trigger": try .value(GestureTriggerConfiguration())]))
                operations.append(.object(["id": .string("action"), "type": .string("operation.set"), "profile": .object(["local": .string("app")]), "edge": .string("bottom"), "slot": .object(["kind": .string("continuous")]), "action": action]))
            } else {
                operations.append(.object(["id": .string("dial"), "type": .string("dial.set"), "profile": .object(["local": .string("app")]), "existing": .string("replace"), "operations": .array([.object(["action": action])])]))
            }
            let p = try plan(operations, service: service)
            if configuration.type == .volume || configuration.type == .brightness {
                XCTAssertFalse(p.ok)
                XCTAssertFalse(service.store.snapshot().actions.contains { $0.configuration == configuration })
                continue
            }
            XCTAssertTrue(p.ok, "\(configuration.type): \(p.diagnostics)")
            guard p.ok else { continue }
            let result = apply(p, service: service)
            XCTAssertTrue(result.ok, "\(configuration.type): \(result.diagnostics)")
            XCTAssertTrue(service.store.snapshot().actions.contains { $0.configuration == configuration })
        }
    }
    @MainActor func testControlPlanAndReadbackIncludeCompleteCommandPayload() throws {
        let service = try controlServiceFixture()
        let operations = try [json(#"{"id":"private","type":"preset.save","name":"Private","action":{"name":"Private","configuration":{"type":"shellCommand","command":"PRIVATE_SENTINEL"}}}"#)]
        let p = try plan(operations, service: service); XCTAssertTrue(p.ok, "\(p.diagnostics)")
        let text = String(decoding: try JSONEncoder().encode(p), as: UTF8.self)
        XCTAssertTrue(text.contains("PRIVATE_SENTINEL"))
        XCTAssertFalse(text.contains("redacted"))
        XCTAssertTrue(apply(p, service: service).ok)
        let readback = service.handle(.init(command: "config.export", arguments: .object(["purpose": .string("private-backup")])))
        XCTAssertTrue(readback.ok)
        XCTAssertTrue(String(decoding: try JSONEncoder().encode(readback), as: UTF8.self).contains("PRIVATE_SENTINEL"))
        let retired = service.handle(.init(command: "config.export", arguments: .object(["purpose": .string("share")])))
        XCTAssertFalse(retired.ok)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(retired), as: UTF8.self).contains("PRIVATE_SENTINEL"))
    }

    @MainActor func testControlCanReviewAndSaveCalendarSourceWithoutApplyingIt() throws {
        let service = try controlServiceFixture(), before = service.store.snapshot()
        let operation = try json(#"{"id":"calendar","type":"package.import","offerID":"com.prizm.caldays"}"#)
        let review = try plan([operation], service: service)
        XCTAssertTrue(review.ok, "\(review.diagnostics)")
        XCTAssertEqual(service.store.snapshot(), before)
        let result = apply(review, service: service)
        XCTAssertTrue(result.ok, "\(result.diagnostics)")
        XCTAssertTrue(service.store.snapshot().sourcePackages.contains { $0.manifest.id == "com.prizm.caldays" })
        XCTAssertEqual(service.store.snapshot().profiles, before.profiles)
    }
    @MainActor func testPackageDescribeReplacesRetiredUsesRead() throws {
        let service = try controlServiceFixture()
        let packageID = "com.prizm.caldays"
        let operation = try json(#"{"id":"calendar","type":"package.import","offerID":"com.prizm.caldays"}"#)
        XCTAssertTrue(apply(try plan([operation], service: service), service: service).ok)
        let revision = try service.store.read().revision
        let args: ControlValue = .object(["id": .string(packageID)])

        let capabilities = service.handle(.init(command: "app.capabilities"))
        let commands = capabilities.data["commands"].array.compactMap { $0["name"].string }
        XCTAssertTrue(commands.contains("package.describe"))
        XCTAssertFalse(commands.contains("package.uses"))

        let obsolete = service.handle(.init(command: "package.uses", arguments: args))
        XCTAssertEqual(obsolete.diagnostics.first?.code, "control.unsupported_command")

        let description = service.handle(.init(command: "package.describe", arguments: args))
        XCTAssertTrue(description.ok, "\(description.diagnostics)")
        XCTAssertEqual(description.data["source"]["packageID"].string, packageID)
        let operations = description.data["manifest"]["operations"].array
        XCTAssertFalse(operations.isEmpty)
        XCTAssertNotNil(operations.first?["configuration"]["executable"].string)
        XCTAssertFalse(operations.first?["configuration"]["arguments"].array.isEmpty ?? true)
        let retired = service.handle(.init(command: "package.describe", arguments: .object([
            "id": .string(packageID), "includeSensitive": .bool(true)
        ])))
        XCTAssertEqual(retired.diagnostics.first?.code, "control.invalid_fields")
        XCTAssertEqual(try service.store.read().revision, revision)
    }

    func testRaycastDirectActionUsesTheSharedPipelineWithoutAnOptionalSource() throws {
        let before = SpiraConfiguration.demo
        let operations: [ControlValue] = [
            try json(#"{"id":"editor","type":"profile.create","bundleIdentifier":"com.example.RaycastValidation"}"#),
            try json(#"{"id":"dial","type":"dial.set","profile":{"local":"editor"},"existing":"replace","operations":[{"action":{"name":"Search Files","title":{"en":"Search Files","zh-Hant":"搜尋檔案"},"configuration":{"type":"raycastCommand","deeplink":"raycast://extensions/raycast/file-search/search-files"}}}]}"#)
        ]
        let after = try ConfigurationPlanner.prepareBatch(ConfigurationControlMutation.decode(operations), in: before, hostVersion: AuthoringCompatibility.minimumHostVersion, offers: NativeContentSources.app.offers, catalog: { try ConfigurationControlMutation.catalog($0) }).candidate
        let profile = try XCTUnwrap(after.profiles.first { $0.bundleIdentifier == "com.example.RaycastValidation" })
        let action = try XCTUnwrap(profile.dial?.localActions.first)
        XCTAssertEqual(action.title?["zh-Hant"], "搜尋檔案")
        XCTAssertEqual(action.type, .raycastCommand)
        XCTAssertTrue(action.isConfigured)
        XCTAssertEqual(after.sourceEntries, before.sourceEntries)
        XCTAssertFalse(try ConfigurationControlMutation.catalog(after).packages.contains { $0.id == "app.spira.raycast" })
        XCTAssertEqual(after.profiles.filter { $0.id != profile.id }, before.profiles)
    }

    func testRelatedSettingsFindStoredOwnersAndMixedRecordedOriginsWithoutSource() throws {
        let packageID = "org.example.related"
        var configuration = SpiraConfiguration.demo
        var first = SpiraAction(id: "related.first", name: "First", configuration: .launchApplication(bundleIdentifier: "com.apple.finder"), isEnabled: false)
        first.origin = .init(packageID: packageID, packageVersion: "1.0.0", contentKind: .operation, contentID: "first")
        var second = first; second.id = "related.second"; second.isEnabled = true
        second.origin = .init(packageID: packageID, packageVersion: "2.0.0", contentKind: .operation, contentID: "second")
        let manual = SpiraAction(id: "related.manual", name: "Manual", configuration: .launchApplication(bundleIdentifier: "com.apple.finder"))
        let dial = DialConfiguration(actionIDs: [first.id, second.id, manual.id], localActions: [first, second, manual],
            origin: .init(packageID: packageID, packageVersion: "1.0.0", contentKind: .gesture, contentID: "dial"))
        configuration.profiles[0].storeDial(dial)
        configuration.profiles[0].setDialEnabled(false)
        var edge = try XCTUnwrap(configuration.profiles[0].edges[.top]?.settings)
        edge.origin = .init(packageID: packageID, packageVersion: "0.9.0", contentKind: .gesture, contentID: "edge")
        configuration.profiles[0].storeGesture(edge)
        let local = try InteractionOwnership.copy(dial).0
        configuration.profiles.append(.init(id: "related.inherit", bundleIdentifier: "org.example.inherit", isEnabled: true))
        configuration.profiles.append(.init(id: "related.blocked", bundleIdentifier: "org.example.blocked", dialOverride: .disabled(nil), isEnabled: true))
        configuration.profiles.append(.init(id: "related.local", bundleIdentifier: "org.example.local", dialOverride: .disabled(local), isEnabled: false))
        configuration.profiles.append(.init(id: "related.empty", bundleIdentifier: "org.example.empty",
            dialOverride: .custom(.init(actionIDs: [], origin: dial.origin)), isEnabled: true))
        // A matching disabled operation is still related; an unused preset is not a placement.
        configuration.savedActionPresets.append(.init(name: "Related preset", action: first))
        let before = configuration
        let rows = configuration.relatedSettings(toPackageID: packageID)
        XCTAssertEqual(rows.map(\.id), ["default/top", "default/dial", "related.empty/dial", "related.local/dial"])
        let global = try XCTUnwrap(rows.first { $0.id == "default/dial" })
        XCTAssertEqual(global.recordedVersions, ["1.0.0", "2.0.0"])
        XCTAssertFalse(global.storedEnabled)
        let localRow = try XCTUnwrap(rows.first { $0.profileID == "related.local" })
        XCTAssertFalse(localRow.storedEnabled); XCTAssertFalse(localRow.profileEnabled)
        XCTAssertEqual(configuration, before)
        // Removing only the container origin still finds referenced operations, including disabled ones.
        configuration.profiles[0].fixtureDial { $0.origin = nil }
        XCTAssertEqual(configuration.relatedSettings(toPackageID: packageID).first { $0.id == "default/dial" }?.recordedVersions, ["1.0.0", "2.0.0"])
        configuration.profiles[0].fixtureDial { $0.actionIDs = [manual.id]; $0.localActions = [manual] }
        XCTAssertFalse(configuration.relatedSettings(toPackageID: packageID).contains { $0.id == "default/dial" })
        XCTAssertTrue(configuration.relatedSettings(toPackageID: "org.example.unknown").isEmpty)
    }

    @MainActor func testAffinityOfferReadbackAndDialWritesShareExistingPipeline() throws {
        let service = try controlServiceFixture(), before = service.store.snapshot()
        let packageID = "app.spira.affinity"
        XCTAssertFalse(before.sourcePackages.contains { $0.manifest.id == packageID })
        let install = try plan([try json(#"{"id":"affinity","type":"package.import","offerID":"app.spira.affinity"}"#)], service: service)
        XCTAssertTrue(install.ok, "\(install.diagnostics)")
        XCTAssertEqual(service.store.snapshot(), before)
        XCTAssertTrue(apply(install, service: service).ok)
        XCTAssertEqual(service.store.snapshot().profiles, before.profiles)
        let args: ControlValue = .object(["id": .string(packageID)])
        let source = service.handle(.init(command: "package.describe", arguments: args)).data["source"]
        let operation: ControlValue = .object(["id": .string("dial"), "type": .string("gesture.apply"),
            "source": source, "gestureID": .string("affinity.dial"),
            "destination": .object(["kind": .string("application"), "bundleIdentifier": .string("com.canva.affinity")]),
            "placement": .object(["kind": .string("dial")]), "existing": .string("replace")])
        let review = try plan([operation], service: service)
        XCTAssertTrue(review.ok, "\(review.diagnostics)")
        XCTAssertTrue(apply(review, service: service).ok)
        let installed = service.store.snapshot()
        let owner = try XCTUnwrap(installed.profiles.first { $0.bundleIdentifier == "com.canva.affinity" })
        XCTAssertTrue(owner.edges.isEmpty)
        XCTAssertEqual(owner.dial?.actionIDs.count, 5)
        XCTAssertEqual(installed.defaultProfile, before.defaultProfile)
        let read = service.handle(.init(command: "package.describe", arguments: args))
        let decoded = try JSONDecoder().decode(ControlResponse.self, from: JSONEncoder().encode(read))
        XCTAssertEqual(decoded.controlProtocolVersion, ControlProtocol.version)
        XCTAssertEqual(decoded.cliProtocolVersion, ControlProtocol.cliVersion)
        XCTAssertEqual(decoded.data["id"].string, packageID)
        XCTAssertEqual(decoded.data["manifest"]["id"].string, packageID)
        XCTAssertEqual(decoded.data["source"], source)
        XCTAssertEqual(try decoded.data["relatedSettings"].decode([PackageRelatedSetting].self), installed.relatedSettings(toPackageID: packageID))
        let listed = service.handle(.init(command: "package.list")).data["items"].array
        XCTAssertFalse(listed.isEmpty)
        XCTAssertTrue(listed.allSatisfy { $0.object["relatedSettings"] == nil })
        for enabled in [false, true] {
            let current = service.store.snapshot()
            let native = try ConfigurationPlanner.prepare([.dialEnabled(profileID: owner.id, enabled: enabled)], in: current).candidate
            let toggle: ControlValue = .object(["id": .string("toggle"), "type": .string(enabled ? "dial.enable" : "dial.disable"), "profile": .object(["id": .string(owner.id)])])
            XCTAssertTrue(apply(try plan([toggle], service: service), service: service).ok)
            XCTAssertEqual(service.store.snapshot(), native)
            XCTAssertEqual(service.store.snapshot().profiles.first { $0.id == owner.id }?.dial, owner.dial)
        }
        let applied = service.store.snapshot()
        let remove = try json(#"{"id":"remove","type":"package.remove","packageID":"app.spira.affinity"}"#)
        XCTAssertTrue(apply(try plan([remove], service: service), service: service).ok)
        XCTAssertEqual(service.store.snapshot().profiles, applied.profiles)
        XCTAssertEqual(service.store.snapshot().relatedSettings(toPackageID: packageID), applied.relatedSettings(toPackageID: packageID))
        XCTAssertFalse(service.handle(.init(command: "package.describe", arguments: args)).ok)
        XCTAssertTrue(apply(try plan([try json(#"{"id":"again","type":"package.import","offerID":"app.spira.affinity"}"#)], service: service), service: service).ok)
        XCTAssertEqual(service.store.snapshot().profiles, applied.profiles)
    }

    @MainActor func testControlCannotImportCoreAsOptionalSource() throws {
        let service = try controlServiceFixture(), before = service.store.snapshot()
        XCTAssertEqual(Set(AppPackageResources.allPackages.map { $0.manifest.id }), Set(AppPackageResources.initialPackages.map { $0.manifest.id } + ["app.spira.finder", "app.spira.safari", "app.spira.resolve", "app.spira.raycast", "com.prizm.caldays", "app.spira.affinity", "app.spira.codex"]))
        let operation = try json(#"{"id":"source","type":"package.import","offerID":"app.spira.windows"}"#)
        let result = try plan([operation], service: service)
        XCTAssertFalse(result.ok)
        XCTAssertEqual(service.store.snapshot(), before)
    }


}

/// A Process may exit while an async PTY driver resumes on another cooperative thread.
/// Its termination callback, rather than waitUntilExit's thread-bound run loop, owns exit.
private final class CLIProcessExit: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Int32?
    private var continuation: CheckedContinuation<Int32, Never>?
    func complete(_ status: Int32) {
        lock.lock(); result = status; let waiter = continuation; continuation = nil; lock.unlock()
        waiter?.resume(returning: status)
    }
    func value() async -> Int32 {
        await withCheckedContinuation { waiter in
            lock.lock()
            if let result { lock.unlock(); waiter.resume(returning: result) }
            else { continuation = waiter; lock.unlock() }
        }
    }
}
