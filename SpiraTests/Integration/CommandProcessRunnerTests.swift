import XCTest
import Darwin

final class CommandProcessRunnerTests: XCTestCase {
    func testDirectArgumentsRemainLiteralAndPreserveEmptyValues() async throws {
        let runner = CommandProcessRunner()
        let result = try await runner.run("/usr/bin/printf", arguments: ["<%s>", "two words", "$(literal)", ""], timeout: 2)
        XCTAssertEqual(result.status, 0)
        XCTAssertEqual(result.stdout, "<two words><$(literal)><>")
        XCTAssertEqual(result.stderr, "")
    }
    func testOutputIsDrainedAndBoundedWhileExitStatusAndDirectoryArePreserved() async throws {
        let runner = CommandProcessRunner()
        let result = try await runner.run("/bin/sh", arguments: ["-c", "pwd; i=0; while [ $i -lt 10000 ]; do printf abcdefghijklmnopqrstuvwxyz; i=$((i+1)); done; printf failure >&2; exit 7"], directory: "/tmp", timeout: 5, outputLimit: 128)
        XCTAssertEqual(result.status, 7)
        XCTAssertTrue(result.stdout.hasPrefix("/tmp\n") || result.stdout.hasPrefix("/private/tmp\n"))
        XCTAssertEqual(result.stdout.utf8.count, 128)
        XCTAssertEqual(result.stderr, "failure")
        XCTAssertTrue(result.truncated)
    }
    func testTimeoutAndCancellationReleaseTheirProcessAndAllowAnotherRequest() async throws {
        let runner = CommandProcessRunner()
        do {
            _ = try await runner.run("/bin/sleep", arguments: ["10"], timeout: 0.05)
            XCTFail("Expected timeout")
        } catch CommandProcessRunner.Failure.timedOut {} catch { XCTFail("Unexpected error: \(error)") }
        let task = Task { try await runner.run("/bin/sleep", arguments: ["10"], timeout: 5) }
        try await Task.sleep(for: .milliseconds(50)); task.cancel()
        do { _ = try await task.value; XCTFail("Expected cancellation") }
        catch CommandProcessRunner.Failure.cancelled {} catch is CancellationError {} catch { XCTFail("Unexpected error: \(error)") }
        for _ in 0..<10 {
            let output = try await runner.run("/usr/bin/true", arguments: [], timeout: 2)
            XCTAssertEqual(output.status, 0)
        }
    }
    func testCancelledShutdownWaitsForAllChildrenAtCapacityAndRejectsNewAdmission() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let runner = CommandProcessRunner()
        let markers = (0..<8).map { root.appendingPathComponent(String($0)) }
        let tasks = markers.map { marker in
            Task { try await runner.run("/bin/sh", arguments: ["-c", "printf $$ > \"$1\"; exec /bin/sleep 10", "fixture", marker.path], timeout: 15) }
        }
        for _ in 0..<200 where !markers.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) {
            try await Task.sleep(for: .milliseconds(10))
        }
        let pids = try markers.map { try XCTUnwrap(Int32(String(contentsOf: $0, encoding: .utf8))) }
        do { _ = try await runner.run("/usr/bin/true", arguments: [], timeout: 1); XCTFail("Expected capacity limit") }
        catch CommandProcessRunner.Failure.busy {} catch { XCTFail("Unexpected error: \(error)") }
        let shutdown = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await runner.shutdown()
        }
        let secondShutdown = Task { await runner.shutdown() }
        await shutdown.value; await secondShutdown.value
        for task in tasks {
            do { _ = try await task.value; XCTFail("Expected shutdown cancellation") }
            catch CommandProcessRunner.Failure.cancelled {} catch { XCTFail("Unexpected error: \(error)") }
        }
        for pid in pids { XCTAssertEqual(kill(pid, 0), -1); XCTAssertEqual(errno, ESRCH) }
        do { _ = try await runner.run("/usr/bin/true", arguments: [], timeout: 1); XCTFail("Expected closed admission") }
        catch CommandProcessRunner.Failure.busy {} catch { XCTFail("Unexpected error: \(error)") }
    }
    func testCancelledBeforeAdmissionNeverLaunches() async {
        let runner = CommandProcessRunner()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await runner.run("/missing", arguments: [], timeout: 1)
        }
        do { _ = try await task.value; XCTFail("Expected cancellation") }
        catch is CancellationError {} catch { XCTFail("Unexpected error: \(error)") }
    }
}

extension CommandProcessRunnerTests {
    func testLaunchObservationIsNotEmittedForRejectedExecutable() async throws {
        let runner = CommandProcessRunner()
        let launched = expectation(description: "Actual child launch")
        let result = try await runner.run("/usr/bin/true", arguments: [], timeout: 2, onLaunch: { launched.fulfill() })
        XCTAssertEqual(result.status, 0)
        await fulfillment(of: [launched], timeout: 2)
        do {
            _ = try await runner.run("/missing/spira-latency-fixture", arguments: [], timeout: 2,
                onLaunch: { XCTFail("A failed launch cannot produce a submitted event") })
            XCTFail("Expected launch failure")
        } catch CommandProcessRunner.Failure.launch {} catch { XCTFail("Unexpected error: \(error)") }
    }
}
