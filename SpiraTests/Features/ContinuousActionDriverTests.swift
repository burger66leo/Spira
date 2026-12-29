import XCTest

final class ContinuousActionDriverTests: XCTestCase {
    private final class Fixture {
        let worker = ContinuousActionWorker(label: "test.scalar.\(UUID())")
        var value: Float = 0.4
        var writes: [Float] = []
        var readable = true
        var succeeds = true
        var valid = true
        var onRead: (() -> Void)?
        var onWrite: (() -> Void)?
        var feedbackValues: [Float] = []
        let minimumInterval: TimeInterval
        init(minimumInterval: TimeInterval = 0) { self.minimumInterval = minimumInterval }
        var completions: [ContinuousActionDriver.Completion] = []
        lazy var driver = ContinuousActionDriver(worker: worker, minimumInterval: minimumInterval, start: { [weak self] in
            guard let self else { return .failure(.suppressed) }
            XCTAssertFalse(Thread.isMainThread)
            return ContinuousActionSession.start(action: .init(name: "Volume", icon: "speaker", configuration: .volume),
                provider: .init(read: {
                    XCTAssertFalse(Thread.isMainThread)
                    self.onRead?(); return self.readable ? self.value : nil
                }, write: {
                    XCTAssertFalse(Thread.isMainThread)
                    guard self.succeeds else { return false }
                    self.value = $0; self.writes.append($0); self.onWrite?(); return true
                })).mapError { .control($0) }
        }, valid: { self.valid }, feedback: { [weak self] result in
            XCTAssertTrue(Thread.isMainThread)
            if case .value(let value, _) = result { self?.feedbackValues.append(value) }
        }, completion: { [weak self] result in
            XCTAssertTrue(Thread.isMainThread); self?.completions.append(result)
        })
        func drain() {
            let done = XCTestExpectation(description: "Worker and main delivery drained")
            worker.enqueue { DispatchQueue.main.async { done.fulfill() } }
            XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 5), .completed)
        }
        func block() -> DispatchSemaphore {
            let gate = DispatchSemaphore(value: 0)
            worker.enqueue { _ = gate.wait(timeout: .now() + 5) }
            return gate
        }
    }

    func testBurstAndReleaseCommitLatestValueExactlyOnce() {
        let f = Fixture(), gate = f.block()
        for i in 1...100 { f.driver.submit(Double(i) / 1000) }
        f.driver.finish(commit: true); f.driver.finish(commit: false)
        gate.signal(); f.drain()
        XCTAssertEqual(f.writes.count, 1)
        XCTAssertEqual(f.completions.count, 1)
        guard case .committed(let value) = f.completions.first else { return XCTFail("Expected commit") }
        XCTAssertEqual(value, 0.4 + Float(0.1 / ContinuousControlTuning.standardTravel), accuracy: 0.00001)
        f.driver.submit(0.3); f.drain()
        XCTAssertEqual(f.writes.count, 1)
    }

    @MainActor func testDeviceProgressAndCommitDoNotWaitForMainQueue() {
        let f = Fixture()
        let written = DispatchSemaphore(value: 0)
        f.onWrite = { written.signal() }
        f.driver.submit(0.01)
        XCTAssertEqual(written.wait(timeout: .now() + 2), .success)
        f.driver.submit(0.02)
        XCTAssertEqual(written.wait(timeout: .now() + 2), .success)
        XCTAssertTrue(f.feedbackValues.isEmpty, "Main queue has not run its progress callback")
        f.driver.finish(commit: true)
        let finished = DispatchSemaphore(value: 0)
        f.worker.enqueue { finished.signal() }
        XCTAssertEqual(finished.wait(timeout: .now() + 2), .success)
        XCTAssertEqual(f.writes.count, 2)
        f.drain()
        XCTAssertTrue(f.feedbackValues.isEmpty, "Terminal cleanup drops pending progress")
        XCTAssertEqual(f.completions.count, 1)
    }

    @MainActor func testStalledMainQueueReceivesOnlyLatestProgress() {
        let f = Fixture()
        let written = DispatchSemaphore(value: 0)
        f.onWrite = { written.signal() }
        for index in 1...50 {
            f.driver.submit(Double(index) / 1000)
            XCTAssertEqual(written.wait(timeout: .now() + 2), .success)
        }
        f.drain()
        XCTAssertEqual(f.feedbackValues.count, 1)
        XCTAssertEqual(f.feedbackValues.last!, f.value)
        f.driver.finish(commit: false); f.drain()
    }

    func testDeviceCadenceCoalescesPendingMotionAndReleaseBypassesDelay() {
        let f = Fixture(minimumInterval: 1)
        f.driver.submit(0.01); f.drain()
        XCTAssertEqual(f.writes.count, 1)
        for index in 2...100 { f.driver.submit(Double(index) / 1000) }
        f.drain()
        XCTAssertEqual(f.writes.count, 1, "Pending motion must not bypass the device interval")
        f.driver.finish(commit: true); f.drain()
        XCTAssertEqual(f.writes.count, 2, "Release immediately flushes only the final position")
        guard case .committed(let value) = f.completions.first else { return XCTFail("Expected commit") }
        XCTAssertEqual(value, 0.4 + Float(0.1 / ContinuousControlTuning.standardTravel), accuracy: 0.00001)
    }

    func testScheduledDeviceUpdateEventuallyAppliesLatestMotionAtBoundedCadence() {
        let f = Fixture(minimumInterval: 0.1)
        let first = expectation(description: "Immediate first write")
        let second = expectation(description: "Latest motion after interval")
        var times: [TimeInterval] = []
        f.onWrite = {
            times.append(ProcessInfo.processInfo.systemUptime)
            if times.count == 1 { first.fulfill() } else { second.fulfill() }
        }
        f.driver.submit(0.01)
        wait(for: [first], timeout: 2)
        for index in 2...100 { f.driver.submit(Double(index) / 1000) }
        wait(for: [second], timeout: 2)
        f.drain()
        XCTAssertEqual(f.writes.count, 2)
        XCTAssertGreaterThanOrEqual(times[1] - times[0], 0.1)
        XCTAssertEqual(f.value, 0.4 + Float(0.1 / ContinuousControlTuning.standardTravel), accuracy: 0.00001)
        f.driver.finish(commit: true); f.drain()
    }

    func testDelayedMotionIsCancelledWithoutReplayAndDoesNotRetainDriver() {
        let worker = ContinuousActionWorker(label: "test.scalar.delayed-lifetime")
        var value: Float = 0.4
        var writes: [Float] = []
        let terminal = expectation(description: "Rollback receipt")
        var driver: ContinuousActionDriver? = ContinuousActionDriver(worker: worker, minimumInterval: 0.1,
            start: {
                ContinuousActionSession.start(action: .init(name: "Volume", icon: "speaker", configuration: .volume),
                    provider: .init(read: { value }, write: { value = $0; writes.append($0); return true })).mapError { .control($0) }
            }, valid: { true }, feedback: { _ in }, completion: { result in
                guard case .cancelled(.restored) = result else { return XCTFail("Expected rollback") }
                terminal.fulfill()
            })
        weak var released = driver
        driver?.submit(0.01)
        let first = expectation(description: "Initial write")
        worker.enqueue { first.fulfill() }
        wait(for: [first], timeout: 2)
        driver?.submit(0.02)
        driver?.finish(commit: false)
        driver = nil
        wait(for: [terminal], timeout: 2)
        let settled = expectation(description: "Past cancelled timer")
        worker.enqueue(after: 0.15) { DispatchQueue.main.async { settled.fulfill() } }
        wait(for: [settled], timeout: 2)
        XCTAssertEqual(writes.count, 2)
        XCTAssertEqual(value, 0.4)
        XCTAssertNil(released)
    }

    func testExternalChangeDuringThrottleWindowIsNeverOverwrittenOnRelease() {
        let f = Fixture(minimumInterval: 1)
        f.driver.submit(0.01); f.drain()
        f.driver.submit(0.1); f.drain()
        f.value = 0.9
        f.driver.finish(commit: true); f.drain()
        XCTAssertEqual(f.value, 0.9)
        XCTAssertEqual(f.writes.count, 1)
        guard case .failed(.control(.ownershipLost), rollback: .skipped(.ownershipLost)) = f.completions.first else {
            return XCTFail("Expected ownership loss without rollback")
        }
    }

    func testMotionDuringSlowWriteDoesNotQueueHistoricalDeviceWrites() {
        let f = Fixture(minimumInterval: 0.1)
        let entered = expectation(description: "Provider write in flight")
        let gate = DispatchSemaphore(value: 0)
        f.onWrite = {
            f.onWrite = nil
            entered.fulfill()
            _ = gate.wait(timeout: .now() + 2)
        }
        f.driver.submit(0.01)
        wait(for: [entered], timeout: 2)
        for index in 2...1000 { f.driver.submit(Double(index) / 10000) }
        f.driver.finish(commit: true)
        gate.signal(); f.drain()
        XCTAssertEqual(f.writes.count, 2)
        XCTAssertEqual(f.value, 0.4 + Float(0.1 / ContinuousControlTuning.standardTravel), accuracy: 0.00001)
        XCTAssertEqual(f.completions.count, 1)
    }

    func testNextContactCapturesBaselineAfterPreviousRollbackOnSharedWorker() {
        let f = Fixture(minimumInterval: 1)
        f.driver.submit(0.01); f.drain()
        f.driver.submit(0.02)
        f.driver.finish(commit: false)
        let terminal = expectation(description: "Next contact committed")
        let next = ContinuousActionDriver(worker: f.worker, start: {
            XCTAssertEqual(f.value, 0.4, "Previous contact must finish rollback before recapture")
            return ContinuousActionSession.start(action: .init(name: "Volume", icon: "speaker", configuration: .volume),
                provider: .init(read: { f.value }, write: { f.value = $0; return true })).mapError { .control($0) }
        }, valid: { true }, feedback: { _ in }, completion: { result in
            guard case .committed = result else { return XCTFail("Expected next contact commit") }
            terminal.fulfill()
        })
        next.submit(0.03); next.finish(commit: true)
        wait(for: [terminal], timeout: 2)
        f.drain()
        XCTAssertEqual(f.value, 0.4 + Float(0.03 / ContinuousControlTuning.standardTravel), accuracy: 0.00001)
    }

    func testCancelBeforeStartReturnsUnchangedWithoutWrites() {
        let f = Fixture(), gate = f.block()
        f.driver.submit(0.1); f.driver.finish(commit: false)
        gate.signal(); f.drain()
        XCTAssertTrue(f.writes.isEmpty)
        guard case .cancelled(.unchanged) = f.completions.first else { return XCTFail("Expected unchanged") }
    }

    func testCancelDuringOwnershipReadPreventsWriteAndReturnsRestored() {
        let f = Fixture()
        f.driver.submit(0.1); f.drain()
        f.onRead = { f.onRead = nil; f.driver.finish(commit: false) }
        f.driver.submit(0.2); f.drain(); f.drain()
        XCTAssertEqual(f.writes.count, 2)
        XCTAssertEqual(f.value, 0.4)
        guard case .cancelled(.restored) = f.completions.first else { return XCTFail("Expected restored") }
    }

    func testReleaseDuringReadStillCommitsLatestPosition() {
        let f = Fixture()
        f.driver.submit(0.1); f.drain()
        f.onRead = { f.onRead = nil; f.driver.finish(commit: true) }
        f.driver.submit(0.2); f.drain(); f.drain()
        XCTAssertEqual(f.writes.count, 2)
        guard case .committed = f.completions.first else { return XCTFail("Expected committed") }
    }

    func testFinalWriteFailureAndRollbackFailureAreBothReturned() {
        let f = Fixture()
        f.driver.submit(0.1); f.drain()
        let gate = f.block()
        f.succeeds = false
        f.driver.submit(0.2); f.driver.finish(commit: true)
        gate.signal(); f.drain()
        guard case .failed(.control(.writeFailed), rollback: .failed(.writeFailed)) = f.completions.first else {
            return XCTFail("Expected both failures")
        }
        XCTAssertEqual(f.writes.count, 1)
    }

    func testCancellationRestoreFailureIsReturned() {
        let f = Fixture()
        f.driver.submit(0.1); f.drain()
        f.succeeds = false; f.driver.finish(commit: false); f.drain()
        guard case .cancelled(.failed(.writeFailed)) = f.completions.first else { return XCTFail("Expected restore failure") }
    }

    func testCompletedDriverReleasesAfterWorkerAndMainReceipt() {
        let worker = ContinuousActionWorker(label: "test.scalar.lifetime")
        let done = expectation(description: "Terminal receipt")
        var driver: ContinuousActionDriver? = ContinuousActionDriver(worker: worker,
            start: { XCTFail("Cancelled before start"); return .failure(.suppressed) }, valid: { true },
            feedback: { _ in XCTFail("Unexpected progress") }, completion: { _ in done.fulfill() })
        weak var released = driver
        driver?.finish(commit: false)
        driver = nil
        wait(for: [done], timeout: 5)
        let drained = expectation(description: "Worker released operation")
        worker.enqueue { DispatchQueue.main.async { drained.fulfill() } }
        wait(for: [drained], timeout: 5)
        XCTAssertNil(released)
    }

    func testExternalValueIsPreservedAndSkipReasonReturned() {
        let f = Fixture()
        f.driver.submit(0.1); f.drain()
        f.value = 0.9; f.driver.finish(commit: false); f.drain()
        guard case .cancelled(.skipped(.ownershipLost)) = f.completions.first else { return XCTFail("Expected ownership skip") }
        XCTAssertEqual(f.value, 0.9)
    }
}
