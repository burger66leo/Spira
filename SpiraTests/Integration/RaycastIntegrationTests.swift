import XCTest
import SpiraExtensionKit

@MainActor final class RaycastIntegrationTests: XCTestCase {
    private let link = "raycast://extensions/example/tools/run"

    private func store() throws -> ConfigurationStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return ConfigurationStore(fileURL: directory.appendingPathComponent("config.json"))
    }
    private func model(_ store: ConfigurationStore, definitions: [GestureSourceDefinition] = AppPackageResources.initialGestures) -> SettingsFeatureModel {
        .init(dependencies: .init(load: { store.snapshot() }, configurationAccess: .memory(load: { store.snapshot() }, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous
                try store.commit(next, previous: previous)
            }),
            chooseApplication: { nil },
            contentCatalog: { config, locale, _ in try .fixture(configuration: config, locale: locale, gestures: definitions) }))
    }

    private func command(_ value: String? = nil) -> SpiraAction {
        .init(name: "Command", icon: "bolt", configuration: .raycastCommand(value ?? link))
    }
    func testNativeAndSDKUseIdenticalLinkEligibility() async throws {
        let values = [link, link + "?fallbackText=hello%20world", link + "?launchType=background",
                      "raycast://anything", link + "?arguments=[]", link + "#fragment", link + "?x=%GG"]
        for value in values {
            let action = SpiraAction(name: "Command", icon: "bolt", configuration: .raycastCommand(value))
            XCTAssertEqual(action.isConfigured, (try? RaycastDeeplink(value)) != nil, value)
        }
    }

    @MainActor func testExecutorRequestsOnceAndNeverClaimsCompletion() async {
        var opened: [URL] = []
        let result = RaycastActionExecutor.execute(link, installed: { true }, open: { opened.append($0); return true })
        XCTAssertEqual(result, .requested)
        XCTAssertEqual(opened.map(\.absoluteString), [link])
        let malformed = RaycastActionExecutor.execute("raycast://wrong", installed: { true }, open: { opened.append($0); return true })
        XCTAssertNotNil(malformed.errorMessage)
        let missing = RaycastActionExecutor.execute(link, installed: { false }, open: { opened.append($0); return true })
        XCTAssertNotNil(missing.errorMessage)
        XCTAssertEqual(opened.count, 1)
        let failed = RaycastActionExecutor.execute(link, installed: { true }, open: { opened.append($0); return false })
        XCTAssertNotNil(failed.errorMessage)
        XCTAssertEqual(opened.count, 2)
    }

    func testCanvasTransportCannotLaunchAndHasNoAvailabilityClaim() async {
        XCTAssertFalseValue(RaycastConnectionTransport.unavailable.available)
        XCTAssertEqual(RaycastConnectionTransport.unavailable.status(), .unavailable)
        XCTAssertEqual(RaycastConnectionTransport.unavailable.test(link), .suppressed)
    }

    func testRaycastCanBeConfiguredInDialAndSurvivesReopen() async throws {
        let store = try store(), feature = model(store)
        feature.composeAction(.dial(nil), profileID: feature.selectedProfileID)
        guard case .composition(let context) = feature.presentedSheet else { return XCTFail("Missing Dial editor") }
        XCTAssertTrueValue(await feature.saveComposition(command(), context: context))
        let configuration = store.snapshot()
        XCTAssertTrue(configuration.resolvedDial(for: nil).actions.contains { $0.configuration == command().configuration })
        XCTAssertEqual(ConfigurationStore(fileURL: store.fileURL).snapshot(), configuration)
        try ConfigurationValidator.validate(configuration)
    }
    func testRaycastEdgeResolvesButLockedSnapshotCannotBeMutated() throws {
        var configuration = SpiraConfiguration.demo
        let index = try XCTUnwrap(configuration.profiles[0].gestureBindings.firstIndex { $0.startRegion == .top })
        let id = try XCTUnwrap(configuration.profiles[0].gestureBindings[index].negativeActionIDs.first)
        let action = try XCTUnwrap(configuration.actions.firstIndex { $0.id == id })
        configuration.fixtureAction(action) { $0.configuration = command().configuration }
        XCTAssertThrowsError(try ConfigurationValidator.validate(configuration)) // The locked source was mutated in place.
        XCTAssertTrue(configuration.resolvedGestures(for: nil).contains { $0.binding.startRegion == .top })
        XCTAssertFalse(configuration.resolvedDial(for: nil).actions.isEmpty)
    }
}
