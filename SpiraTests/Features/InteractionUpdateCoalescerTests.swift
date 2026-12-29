import XCTest

final class InteractionUpdateCoalescerTests: XCTestCase {
    func testBackgroundBurstDeliversLatestValuesOnMainActor() {
        let done = expectation(description: "Main delivery")
        let updates = InteractionUpdateCoalescer(interval: 0.05)
        DispatchQueue.global().async {
            for i in 0..<1000 {
                updates.submit {
                    XCTAssertTrue(Thread.isMainThread); XCTAssertEqual(i, 999); done.fulfill()
                }
            }
        }
        wait(for: [done], timeout: 5)
    }

    @MainActor func testReleaseFlushAndStaleDeliveryCannotDrainNextContact() {
        let updates = InteractionUpdateCoalescer(interval: 0.01)
        var values: [Int] = []
        updates.submit { values.append(1) }
        updates.submit { values.append(2) }
        updates.takePending().forEach { $0() }
        let done = expectation(description: "Next contact")
        updates.submit { values.append(3); done.fulfill() }
        wait(for: [done], timeout: 5)
        XCTAssertEqual(values, [2, 3])
    }

    @MainActor func testCancelledMailboxNeverReplays() {
        let updates = InteractionUpdateCoalescer(interval: 0.01)
        updates.submit { XCTFail("Cancelled write replayed") }
        _ = updates.takePending()
        let done = expectation(description: "Past old deadline")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { done.fulfill() }
        wait(for: [done], timeout: 5)
    }
}

extension InteractionUpdateCoalescerTests {
    func testLatencyDisabledAndCapacityDoNotInventCompleteEvidence() {
        let off = TriggerLatency(enabled: false)
        XCTAssertNil(off.begin())
        XCTAssertTrue(off.snapshot().events.isEmpty)
        var now = 10.0
        let recorder = TriggerLatency(enabled: true, capacity: 2, clock: { now })
        let trace = recorder.begin()!
        now += 0.01; recorder.mark(trace, .decision, route: "dial")
        now += 0.01; recorder.mark(trace, .submitted)
        let snapshot = recorder.snapshot()
        XCTAssertEqual(snapshot.events.count, 2)
        XCTAssertEqual(snapshot.dropped, 1)
        XCTAssertEqual(snapshot.events[0].trace, trace)
        XCTAssertEqual(snapshot.events[1].time - trace.start, 0.01, accuracy: 0.000001)
    }

    func testLatencySnapshotRemainsImmutableAcrossChunkBoundaries() {
        let recorder = TriggerLatency(enabled: true, capacity: 600, clock: { 20 })
        let trace = recorder.begin()!
        for _ in 0..<255 { recorder.mark(trace, .engineBegin) }
        let before = recorder.snapshot()
        for _ in 0..<300 { recorder.mark(trace, .submitted) }
        XCTAssertEqual(before.events.count, 256)
        XCTAssertEqual(recorder.snapshot().events.count, 556)
        XCTAssertEqual(recorder.snapshot().dropped, 0)
    }
}

extension InteractionUpdateCoalescerTests {
    @MainActor func testDiscreteExecutionDoesNotWaitForOrReplayOnVisualCompletion() {
        var order: [String] = []
        var visualCompletion: (() -> Void)?
        InteractionCompletionDelivery.finish(dismiss: {
            order.append("dismissStarted")
            visualCompletion = { order.append("dismissEnded") }
        }, execute: { order.append("executed") })
        XCTAssertEqual(order, ["dismissStarted", "executed"])
        // New contact work may already exist when the old animation finishes.
        order.append("newContact")
        visualCompletion?()
        XCTAssertEqual(order, ["dismissStarted", "executed", "newContact", "dismissEnded"])
        XCTAssertEqual(order.filter { $0 == "executed" }.count, 1)
    }
}
