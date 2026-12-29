import XCTest

@MainActor final class SettingsPersistenceTests: XCTestCase {
    func testEditorRefreshesCommittedStoreThroughItsInjectedSnapshotContract() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConfigurationStore(fileURL: root.appendingPathComponent("config.json"))
        let dependencies = SettingsDependencies(load: store.snapshot, configurationAccess: .memory(load: store.snapshot, acceptPrepared: { prepared in
                _ = try store.configurationEngine.commit(prepared)
            }),
            chooseApplication: { nil })
        let model = SettingsFeatureModel(dependencies: dependencies)
        let original = try store.read()
        var next = original.configuration; next.profiles[0].setDialEnabled(false)
        try store.commit(next, previous: original.configuration)
        XCTAssertEqual(model.configuration, original.configuration)
        XCTAssertNotEqual(try store.read().revision, original.revision)
        model.refresh()
        XCTAssertEqual(model.configuration, next)
    }

    func testUnknownWriteBlocksAllFurtherWritesUntilExplicitAuthoritativeReview() async throws {
        var stored = SpiraConfiguration.demo, writes = 0, reads = 0
        let unknownID = UUID()
        var access = SettingsConfigurationAccess.memory(load: { stored }, acceptPrepared: { stored = $0.candidate })
        access.perform = { operations, previous, catalog in
            writes += 1
            stored = try ConfigurationPlanner.prepare(operations, in: previous, catalog: catalog).candidate
            if writes == 1 { throw SettingsWriteOutcomeUnknown(requestID: unknownID) }
            return stored
        }
        access.read = { reads += 1; return stored }
        let document = SettingsDocumentModel(persistence: .init(load: { stored }, loadError: { nil },
            configurationAccess: access))
        XCTAssertFalseValue(await document.perform([.dialEnabled(profileID: AppProfile.defaultID, enabled: false)]))
        XCTAssertEqual(document.unknownRequestID, unknownID)
        XCTAssertFalse(stored.defaultProfile.isDialEnabled) // The reply was lost after the write.
        XCTAssertFalseValue(await document.perform([.dialEnabled(profileID: AppProfile.defaultID, enabled: true)]))
        document.reload() // An ordinary mirror update does not acknowledge unknown.
        XCTAssertEqual(document.unknownRequestID, unknownID)
        XCTAssertEqual(writes, 1); XCTAssertEqual(reads, 0)
        XCTAssertTrueValue(await document.reviewLatest())
        XCTAssertNil(document.unknownRequestID)
        XCTAssertEqual(reads, 1); XCTAssertFalse(document.configuration.defaultProfile.isDialEnabled)
        XCTAssertTrueValue(await document.perform([.dialEnabled(profileID: AppProfile.defaultID, enabled: true)]))
        XCTAssertEqual(writes, 2)
    }

    func testUnknownWriteQueriesOriginalIDBeforeManualReadAndNeverResubmits() async throws {
        var stored = SpiraConfiguration.demo, writes = 0, reads = 0, queries: [UUID] = []
        let id = UUID()
        var status: ConfigurationWriteOutcome.Status = .inProgress
        var access = SettingsConfigurationAccess.memory(load: { stored }, acceptPrepared: { stored = $0.candidate })
        access.perform = { _, _, _ in writes += 1; throw SettingsWriteOutcomeUnknown(requestID: id) }
        access.read = { reads += 1; return stored }
        access.writeResult = { requested in queries.append(requested); return .init(status: status) }
        let document = SettingsDocumentModel(persistence: .init(load: { stored }, loadError: { nil }, configurationAccess: access))
        XCTAssertFalseValue(await document.perform([.dialEnabled(profileID: AppProfile.defaultID, enabled: false)]))
        XCTAssertFalseValue(await document.reviewLatest())
        XCTAssertEqual(document.unknownRequestID, id); XCTAssertEqual(reads, 0)
        status = .unavailable
        XCTAssertTrueValue(await document.reviewLatest())
        XCTAssertEqual(queries, [id, id]); XCTAssertEqual(reads, 1); XCTAssertEqual(writes, 1)
        XCTAssertNil(document.unknownRequestID)
        XCTAssertEqual(document.configuration, stored)
    }

    func testImmediateEditsSurviveDiskStoreRecreation() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("config.json")
        let store = ConfigurationStore(fileURL: url)
        try store.commit(.withSampleAppDials, previous: store.snapshot())
        let dependencies = SettingsDependencies(load: store.snapshot, configurationAccess: .memory(load: store.snapshot, acceptPrepared: { prepared in
                _ = try store.configurationEngine.commit(prepared)
            }),
            chooseApplication: { nil })
        let model = SettingsFeatureModel(dependencies: dependencies)
        await model.requestNavigation(.profile("safari"))
        await model.setProfileEnabled(false, profileID: model.selectedProfileID)
        await model.requestNavigation(.gesture("top"))
        XCTAssertTrueValue(await model.convertToCustom(model.selectedGesture!, profileID: model.selectedProfileID))
        var binding = model.selectedGesture!; binding.hapticEnabled = false; binding.configureCustomFixture(stageCount: 2)
        binding.configureCustomFixture {
            if case .staged(var stages) = $0.operation {
                stages[1].positiveActionID = ""
                $0.operation = .staged(stages)
            }
        }
        let operations = try GestureConfigurationCommand.editing(binding, profileID: model.selectedProfileID, in: model.configuration)
        _ = try GestureConfigurationCommand.applying(operations, to: model.configuration)
        XCTAssertTrueValue(await model.updateGesture(binding, profileID: model.selectedProfileID), model.message ?? "")
        model.addAction(profileID: model.selectedProfileID)
        guard case .composition(let context) = model.presentedSheet else { return XCTFail("Expected composer") }
        let action = SpiraAction(name: "Command", icon: "bolt", configuration: .raycastCommand("raycast://extensions/fixture/tools/run"))
        XCTAssertTrueValue(await model.saveComposition(action, context: context))
        let reloaded = ConfigurationStore(fileURL: url)
        XCTAssertNil(reloaded.loadError)
        XCTAssertEqual(reloaded.snapshot(), model.configuration)
    }
}
