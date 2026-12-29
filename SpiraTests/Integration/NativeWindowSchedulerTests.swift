import XCTest
import Foundation

final class NativeWindowSchedulerTests: XCTestCase {
    @MainActor func testForeignOpaqueCaptureCannotReachNativeWindowExecution() {
        final class ForeignCapture: ActionWindowCapture {}
        let f = NativeWindowEngineTests.Fixture()
        let executor = NativeWindowActionExecutor(engine: NativeWindowEngine(access: f.access))
        var result: ActionResult?
        executor.execute(.command(.leftHalf), context: .init(frontmostPID: 42,
            frontmostBundleIdentifier: "fixture", windowCapture: ForeignCapture()), valid: { true },
            displays: [f.display]) { result = $0 }
        XCTAssertEqual(result?.receipt.status, .unavailable)
    }

    @MainActor func testFastCommitContinuesItsOwnCaptureWithoutBlockingMainOrQueuingAnotherCommand() async {
        let f = NativeWindowEngineTests.Fixture()
        var access = f.access
        let originalFocus = access.focused
        let gate = DispatchSemaphore(value: 0)
        var first = true
        access.focused = { pid in
            if first { first = false; _ = gate.wait(timeout: .now() + 2) }
            return originalFocus(pid)
        }
        let engine = NativeWindowEngine(access: access, clock: { f.now })
        let executor = NativeWindowActionExecutor(engine: engine)
        let capture = executor.capture(pid: 42, debugModeEnabled: false)
        let context = ActionContext(frontmostPID: 42, frontmostBundleIdentifier: "fixture", windowCapture: capture)
        let finished = expectation(description: "capture then one placement")
        let rejected = expectation(description: "no second pending command")
        let responsive = expectation(description: "main remains responsive")
        executor.execute(.command(.leftHalf), context: context, valid: { true }, displays: [f.display]) { result in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertEqual(result, .success)
            finished.fulfill()
        }
        executor.execute(.command(.rightHalf), context: context, valid: { true }, displays: [f.display]) { result in
            XCTAssertEqual(result.receipt.status, .unavailable)
            rejected.fulfill()
        }
        DispatchQueue.main.async { responsive.fulfill(); gate.signal() }
        await fulfillment(of: [finished, rejected, responsive], timeout: 3)
        XCTAssertEqual(f.writes, 3)
        XCTAssertEqual(f.frames[f.target.fixtureID]?.minX, f.display.visibleFrame.minX)
    }

    @MainActor func testReleaseContinuesItsOwnPreviewReservationAndRejectsAnotherCommand() async {
        let f = NativeWindowEngineTests.Fixture()
        var access = f.access
        let focused = access.focused
        let gate = DispatchSemaphore(value: 0)
        var first = true
        access.focused = { pid in
            if first { first = false; _ = gate.wait(timeout: .now() + 2) }
            return focused(pid)
        }
        let executor = NativeWindowActionExecutor(engine: NativeWindowEngine(access: access, clock: { f.now }))
        let capture = NativeWindowCapture(); capture.resolve(f.target)
        let context = ActionContext(frontmostPID: 42, frontmostBundleIdentifier: "fixture", windowCapture: capture)
        let preview = expectation(description: "read-only destination")
        let committed = expectation(description: "release continues preview")
        executor.preview(.command(.leftHalf), capture: capture, valid: { true }, debugModeEnabled: false, displays: [f.display]) { result in
            XCTAssertEqual(result, .destination(WindowGeometry.frame(for: .leftHalf, display: f.display)!))
            preview.fulfill()
        }
        executor.execute(.command(.leftHalf), context: context, valid: { true }, displays: [f.display]) { result in
            XCTAssertEqual(result, .success); committed.fulfill()
        }
        executor.execute(.command(.rightHalf), context: context, valid: { true }, displays: [f.display]) { result in
            XCTAssertEqual(result.receipt.status, .unavailable)
        }
        gate.signal()
        await fulfillment(of: [preview, committed], timeout: 3)
        XCTAssertEqual(f.writes, 3)
    }
    @MainActor func testPendingAndCancelledPreviewsNeverWrite() async {
        let f = NativeWindowEngineTests.Fixture()
        let executor = NativeWindowActionExecutor(engine: f.engine)
        let capture = NativeWindowCapture()
        executor.preview(.command(.leftHalf), capture: capture, valid: { true }, debugModeEnabled: false, displays: [f.display]) {
            XCTAssertEqual($0, .deferred)
        }
        capture.resolve(f.target)
        executor.preview(.command(.leftHalf), capture: capture, valid: { false }, debugModeEnabled: false, displays: [f.display]) {
            XCTAssertEqual($0, .unavailable)
        }
        XCTAssertEqual(f.writes, 0)
    }

    @MainActor func testDisabledCommitCannotWriteAfterCaptureResolves() async {
        let f = NativeWindowEngineTests.Fixture()
        let executor = NativeWindowActionExecutor(engine: f.engine)
        let capture = executor.capture(pid: 42, debugModeEnabled: false)
        let context = ActionContext(frontmostPID: 42, frontmostBundleIdentifier: "fixture", windowCapture: capture)
        let finished = expectation(description: "suppressed commit")
        executor.execute(.command(.leftHalf), context: context, valid: { false }, displays: [f.display]) { result in
            XCTAssertEqual(result, .suppressed); finished.fulfill()
        }
        await fulfillment(of: [finished], timeout: 1)
        XCTAssertEqual(f.writes, 0)
    }
    @MainActor func testPreviewExpiryAtDeliveryCanRetrySameCapture() async {
        let f = NativeWindowEngineTests.Fixture()
        let queued = expectation(description: "Preview queued for main delivery")
        var delivery: (() -> Void)?; var replies = 0
        let executor = NativeWindowActionExecutor(engine: f.engine, deliver: { work in
            DispatchQueue.main.async {
                replies += 1
                if replies == 1 { delivery = work; queued.fulfill() } else { work() }
            }
        })
        let capture = NativeWindowCapture(); capture.resolve(f.target)
        var result: NativeWindowPreviewResult?
        executor.preview(.command(.leftHalf), capture: capture, valid: { true }, debugModeEnabled: false, displays: [f.display]) { result = $0 }
        await fulfillment(of: [queued], timeout: 2)
        f.now = NativeWindowEngine.previewTimeout
        delivery?(); XCTAssertEqual(result, .expired)
        let retry = expectation(description: "Fresh preview")
        executor.preview(.command(.leftHalf), capture: capture, valid: { true }, debugModeEnabled: false, displays: [f.display]) {
            guard case .destination = $0 else { return XCTFail("Expected a fresh destination") }
            retry.fulfill()
        }
        await fulfillment(of: [retry], timeout: 2)
        XCTAssertEqual(f.writes, 0)
    }

    @MainActor func testPreviewCancellationAtDeliveryRejectsDestination() async {
        let f = NativeWindowEngineTests.Fixture()
        let queued = expectation(description: "Queued reply")
        var delivery: (() -> Void)?; var valid = true
        let executor = NativeWindowActionExecutor(engine: f.engine, deliver: { work in
            DispatchQueue.main.async { delivery = work; queued.fulfill() }
        })
        let capture = NativeWindowCapture(); capture.resolve(f.target)
        var result: NativeWindowPreviewResult?
        executor.preview(.command(.leftHalf), capture: capture, valid: { valid }, debugModeEnabled: false, displays: [f.display]) { result = $0 }
        await fulfillment(of: [queued], timeout: 2)
        valid = false; delivery?()
        XCTAssertEqual(result, .unavailable); XCTAssertEqual(f.writes, 0)
    }

    @MainActor func testQueueWaitConsumesExecutionDeadlineWithoutWriting() async {
        let f = NativeWindowEngineTests.Fixture()
        let entered = expectation(description: "Capture blocked")
        let gate = DispatchSemaphore(value: 0)
        var access = f.access
        access.focused = { _ in entered.fulfill(); _ = gate.wait(timeout: .now() + 2); return f.target }
        let executor = NativeWindowActionExecutor(engine: NativeWindowEngine(access: access, clock: { f.now }))
        let capture = executor.capture(pid: 42, debugModeEnabled: false)
        await fulfillment(of: [entered], timeout: 2)
        let done = expectation(description: "Expired command")
        executor.execute(.command(.leftHalf), context: .init(frontmostPID: 42, frontmostBundleIdentifier: "fixture", windowCapture: capture), valid: { true }, displays: [f.display]) {
            XCTAssertEqual($0.receipt.diagnosticCode, "window.unverified"); done.fulfill()
        }
        f.now = 1; gate.signal()
        await fulfillment(of: [done], timeout: 2)
        XCTAssertEqual(f.writes, 0)
    }

    private final class ObservedCenter: NotificationCenter, @unchecked Sendable {
        var removals = 0
        override func removeObserver(_ observer: Any) { removals += 1; super.removeObserver(observer) }
    }

    func testLifecycleExecutorReleasesObserverAndItself() {
        let f = NativeWindowEngineTests.Fixture(), center = ObservedCenter()
        var executor: NativeWindowActionExecutor? = NativeWindowActionExecutor(engine: f.engine, observeLifecycle: true, notificationCenter: center)
        weak var released = executor
        executor = nil
        XCTAssertNil(released); XCTAssertEqual(center.removals, 1)
    }

}
