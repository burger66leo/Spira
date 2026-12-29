import XCTest

@MainActor final class SettingsHelperTerminationTests: XCTestCase {
    func testGracefulExitWaitsForCleanupWithoutForcing() async {
        var time = 0.0, exited = false, requests = 0, forced = 0
        let target = SettingsHelperTermination.Target(isTerminated: { exited }, terminate: { requests += 1 }, forceTerminate: { forced += 1 })
        await SettingsHelperTermination.waitForExit(target, grace: 5, now: { time }, pause: {
            time += 1; if time == 3 { exited = true }; await Task.yield()
        })
        XCTAssertEqual(requests, 1); XCTAssertEqual(forced, 0); XCTAssertEqual(time, 3)
    }
    func testForceOccursOnlyAtDeadlineAndWaitsForObservedExit() async {
        var time = 0.0, exited = false, events: [String] = []
        let target = SettingsHelperTermination.Target(isTerminated: { exited }, terminate: { events.append("normal") }, forceTerminate: {
            XCTAssertEqual(time, 5); events.append("force")
        })
        await SettingsHelperTermination.waitForExit(target, grace: 5, now: { time }, pause: {
            time += 1; if time == 6 { exited = true }; await Task.yield()
        })
        XCTAssertEqual(events, ["normal", "force"]); XCTAssertEqual(time, 6)
    }
    func testAlreadyExitedAndDeadlineExitNeverForce() async {
        var time = 0.0, exited = true, normal = 0, forced = 0
        let target = SettingsHelperTermination.Target(isTerminated: { exited }, terminate: { normal += 1 }, forceTerminate: { forced += 1 })
        await SettingsHelperTermination.waitForExit(target, now: { time }, pause: { time += 1 })
        XCTAssertEqual(normal, 0)
        exited = false
        await SettingsHelperTermination.waitForExit(target, grace: 5, now: { time }, pause: { time += 1; if time == 5 { exited = true } })
        XCTAssertEqual(normal, 1); XCTAssertEqual(forced, 0)
    }
    func testRelaunchWatcherDoesNotOpenWhileOldProcessIsAlive() throws {
        try checkRelaunchWatcher(pid: ProcessInfo.processInfo.processIdentifier, shouldOpen: false)
    }

    func testRelaunchWatcherOpensAfterObservedProcessExit() throws {
        let old = Process()
        old.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try old.run(); old.waitUntilExit()
        try checkRelaunchWatcher(pid: old.processIdentifier, shouldOpen: true)
    }

    private func checkRelaunchWatcher(pid: Int32, shouldOpen: Bool) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let marker = root.appendingPathComponent("reopened app; $(must-not-run)")
        let watcher = Process()
        watcher.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Run the production script with a short deadline and an inert opener.
        watcher.arguments = ["-c", SettingsHelperTermination.relaunchScript, "spira-relaunch",
            marker.path, String(pid), "2", "0.01", "/usr/bin/touch"]
        try watcher.run(); watcher.waitUntilExit()
        XCTAssertEqual(watcher.terminationStatus, shouldOpen ? 0 : 1)
        XCTAssertEqual(FileManager.default.fileExists(atPath: marker.path), shouldOpen)
    }

}
