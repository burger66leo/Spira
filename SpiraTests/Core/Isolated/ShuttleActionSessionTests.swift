import XCTest

final class ShuttleActionSessionTests: XCTestCase {
    private final class Clock {
        final class Job {
            let deadline: Double
            let callback: () -> Void
            var cancelled = false
            init(_ deadline: Double, _ callback: @escaping () -> Void) { self.deadline = deadline; self.callback = callback }
        }
        var time = 0.0
        var jobs: [Job] = []
        var output: [ShuttleActionSession.Command] = []
        var permitted = true
        var foreground = true
        var focusValid = true
        var failures: [ShuttleActionSession.Failure] = []
        var rejectedResult: ActionResult = .failed("injected")
        var rejectedCommand: ShuttleActionSession.Command?
        lazy var session = ShuttleActionSession(now: { self.time }, schedule: { delay, callback in
            let job = Job(self.time + delay, callback); self.jobs.append(job)
            return { job.cancelled = true }
        }, valid: { self.permitted && self.foreground && self.focusValid }, canStop: { self.foreground && self.focusValid }, send: {
            self.output.append($0); return $0 == self.rejectedCommand ? self.rejectedResult : .requested
        }, failed: { self.failures.append($0) })
        func advance(_ amount: Double) {
            let end = time + amount
            while let next = jobs.filter({ !$0.cancelled && $0.deadline <= end + 1e-9 }).min(by: { $0.deadline < $1.deadline }) {
                next.cancelled = true; time = next.deadline; next.callback()
            }
            time = end
        }
    }
    func testBaselineAndPacedIncreasesWithoutRepeatedSameTierCommands() {
        let c = Clock(); c.session.submit(3)
        XCTAssertEqual(c.output, [.stop])
        c.advance(0.099); XCTAssertEqual(c.output, [.stop])
        c.advance(0.001); XCTAssertEqual(c.output, [.stop, .forward])
        c.advance(0.080); XCTAssertEqual(c.output, [.stop, .forward, .forward, .forward])
        for _ in 0..<100 { c.session.submit(3) }
        c.advance(1); XCTAssertEqual(c.output.count, 4)
    }
    func testSlowdownAndReverseUseLatestDesiredTierDuringRestart() {
        let c = Clock(); c.session.submit(3); c.advance(0.2)
        c.session.submit(1); XCTAssertEqual(c.output.last, .stop)
        c.advance(0.02); c.session.submit(-2)
        c.advance(0.079); XCTAssertEqual(c.output.last, .stop)
        c.advance(0.041)
        XCTAssertEqual(Array(c.output.suffix(3)), [.stop, .reverse, .reverse])
    }
    func testDirectionReversalIsImmediateAndDoesNotResetWithStop() {
        for sign in [-1, 1] {
            let c = Clock(); c.session.submit(sign * 3); c.advance(0.2)
            let before = c.output.count
            c.session.submit(-sign * 3)
            XCTAssertEqual(c.output.count, before + 1)
            XCTAssertEqual(c.output.last, sign > 0 ? .reverse : .forward)
            c.advance(0.08)
            XCTAssertEqual(c.output.filter { $0 == .stop }.count, 1)
        }
    }
    func testNeutralCancelsRestartAndStaleCallbackCannotReplay() {
        let c = Clock(); c.session.submit(3); c.advance(0.2)
        c.session.submit(1)
        let stale = c.jobs.last!.callback
        c.session.submit(0); let count = c.output.count
        c.advance(1); stale()
        XCTAssertEqual(c.output.count, count)
        c.session.submit(-1); XCTAssertEqual(c.output.last, .reverse)
    }
    func testLiftStopsNowAndCancelsQueuedIncrementsAndFutureSubmissions() {
        let c = Clock(); c.session.submit(3); c.advance(0.1)
        let stale = c.jobs.last!.callback
        c.session.finish(); XCTAssertEqual(c.output, [.stop, .forward, .stop])
        c.advance(1); stale(); c.session.submit(-3)
        XCTAssertEqual(c.output, [.stop, .forward, .stop])
    }
    func testLiftWhileRestartingNeverResumes() {
        let c = Clock(); c.session.submit(3); c.advance(0.2); c.session.submit(1)
        c.session.finish(); let count = c.output.count
        c.advance(1); XCTAssertEqual(c.output.count, count); XCTAssertEqual(c.output.last, .stop)
    }
    func testFocusLossDoesNotSendStopOrResumeOnReturn() {
        let c = Clock(); c.session.submit(3); c.advance(0.1)
        c.foreground = false; c.session.finish(stop: false); let count = c.output.count
        c.foreground = true; c.advance(1); c.session.submit(3)
        XCTAssertEqual(c.output.count, count)
    }
    func testFocusGenerationLossCannotResumeOrStopAfterQuickReturn() {
        let c = Clock(); c.session.submit(3); c.advance(0.1)
        c.focusValid = false // Workspace changed, even if the captured PID is foreground again.
        c.advance(0.1); let count = c.output.count
        c.focusValid = true; c.session.submit(-3); c.advance(1)
        XCTAssertEqual(c.output.count, count)
        XCTAssertEqual(c.output, [.stop, .forward])
    }
    func testExecutionDisableStillStopsOwnedForegroundPlayback() {
        let c = Clock(); c.session.submit(3); c.advance(0.1)
        c.permitted = false; c.session.finish()
        XCTAssertEqual(c.output, [.stop, .forward, .stop])
    }
    func testUntouchedSessionAndNeutralDoNotSendCommands() {
        let c = Clock(); c.session.submit(0); c.session.finish(); XCTAssertTrue(c.output.isEmpty)
    }
    func testRejectedBaselineOrDirectionEndsSessionWithoutDelayedRestart() {
        for command: ShuttleActionSession.Command in [.stop, .forward] {
            let c = Clock(); c.rejectedCommand = command
            c.session.submit(3); c.advance(0.2)
            XCTAssertTrue(c.output.contains(command))
            let count = c.output.count
            c.rejectedCommand = nil
            c.session.submit(-3); c.advance(1)
            XCTAssertEqual(c.output.count, count, "Recovery requires a new session after release")
        }
    }
    func testRejectedStopOnReleaseDoesNotQueuePlaybackOrRetryLater() {
        let c = Clock(); c.session.submit(3); c.advance(0.2)
        c.rejectedCommand = .stop; c.session.finish()
        XCTAssertEqual(c.output.last, .stop)
        let count = c.output.count
        c.rejectedCommand = nil; c.advance(1); c.session.submit(-3)
        XCTAssertEqual(c.output.count, count)
    }
    func testBaselineFailureRetainsResultOnceAndDoesNotRetryStop() {
        let c = Clock(); c.rejectedCommand = .stop
        c.rejectedResult = .unavailable("permission")
        c.session.submit(3); c.session.finish(); c.advance(1)
        XCTAssertEqual(c.output, [.stop])
        XCTAssertEqual(c.failures, [.init(phase: .command, command: .stop,
            result: .unavailable("permission"), cleanup: nil, stopUnconfirmed: true)])
    }
    func testFailedIncreasePreservesOriginalErrorAndCleanupResult() {
        let c = Clock(); c.session.submit(1); c.advance(0.1)
        c.rejectedCommand = .forward
        c.session.submit(3); c.advance(1); c.session.finish()
        XCTAssertEqual(c.output, [.stop, .forward, .forward, .stop])
        XCTAssertEqual(c.failures, [.init(phase: .command, command: .forward,
            result: .failed("injected"), cleanup: .requested, stopUnconfirmed: false)])
    }
    func testNeutralStopFailureIsNotRetriedAndRetiresPendingWork() {
        let c = Clock(); c.session.submit(3); c.advance(0.1)
        let stale = c.jobs.last!.callback
        c.rejectedCommand = .stop; c.session.submit(0)
        c.session.finish(); stale(); c.advance(1)
        XCTAssertEqual(c.output, [.stop, .forward, .stop])
        XCTAssertEqual(c.failures.count, 1)
        XCTAssertEqual(c.failures.first?.command, .stop)
        XCTAssertEqual(c.failures.first?.phase, .command)
        XCTAssertEqual(c.failures.first?.stopUnconfirmed, true)
    }
    func testReleaseStopFailureReportsExactlyOnceAndPreservesError() {
        let c = Clock(); c.session.submit(1); c.advance(0.1)
        c.rejectedCommand = .stop
        c.session.finish(); c.session.finish(); c.session.submit(-3); c.advance(1)
        XCTAssertEqual(c.failures, [.init(phase: .completion, command: .stop,
            result: .failed("injected"), cleanup: nil, stopUnconfirmed: true)])
    }
    func testDirectionAndCleanupFailuresAreOneTerminalOutcome() {
        var time = 0.0
        var callback: (() -> Void)?
        var failures: [ShuttleActionSession.Failure] = []
        var fail = false
        let session = ShuttleActionSession(now: { time }, schedule: { _, next in callback = next; return {} },
            valid: { true }, canStop: { true }, send: { command in
                if fail { return .failed(command == .stop ? "cleanup" : "direction") }
                return .requested
            }, failed: { failures.append($0) })
        session.submit(1); time = 0.1; callback?()
        fail = true; session.submit(-1); session.finish()
        XCTAssertEqual(failures, [.init(phase: .command, command: .reverse,
            result: .failed("direction"), cleanup: .failed("cleanup"), stopUnconfirmed: true)])
    }
    func testSuppressionAndFocusCancellationAreNotTransportErrors() {
        let c = Clock(); c.rejectedCommand = .stop; c.rejectedResult = .suppressed
        c.session.submit(1)
        XCTAssertEqual(c.failures.first?.result, .suppressed)
        XCTAssertNil(c.failures.first?.result.receipt.diagnosticCode)
        let other = Clock(); other.session.submit(1); other.advance(0.1)
        other.foreground = false; other.session.finish(stop: false)
        XCTAssertTrue(other.failures.isEmpty)
    }

}
