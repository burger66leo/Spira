import XCTest

@MainActor final class AppUpdatePresentationTests: XCTestCase {
    func testRemoteSnapshotNeverEchoesCommandsAndUserChangesForwardOnce() {
        let mirror = AppUpdatePresentation()
        var commands: [SettingsUpdateCommand] = []
        mirror.remoteAction = { commands.append($0) }
        mirror.receivePresentation(.init(version: "fixture", configured: true, canCheck: true,
            automatic: true, beta: true))
        XCTAssertTrue(commands.isEmpty)
        XCTAssertEqual(mirror.installedVersion, "fixture")
        mirror.automaticallyChecksForUpdates = false
        mirror.includesBetaUpdates = false
        mirror.checkForUpdates()
        XCTAssertEqual(commands.count, 3)
        guard case .automatic(false) = commands[0], case .beta(false) = commands[1], case .check = commands[2] else {
            return XCTFail("Mirror must only forward commands")
        }
        mirror.remoteAction = nil
        mirror.checkForUpdates()
        XCTAssertEqual(commands.count, 3)
    }
}
