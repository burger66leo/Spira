import XCTest

final class HapticPulseSchedulerTests: XCTestCase {
    private final class Fixture {
        var work: [(TimeInterval, () -> Void)] = []
        var main: [() -> Void] = []
        var valid = true
        var supported = true
        var pulses = 0
        var fallbacks = 0
        lazy var scheduler = HapticPulseScheduler(clock: { 10 }, schedule: { [weak self] delay, work in
            self?.work.append((delay, work))
        }, main: { [weak self] work in self?.main.append(work) })
        func submit(_ count: Int = 1, rail: Bool = true) {
            scheduler.submit(count: count, rail: rail, valid: { [weak self] in self?.valid == true },
                pulse: { [weak self] in
                    guard let self else { return false }
                    pulses += 1; return supported
                }, fallback: { [weak self] in self?.fallbacks += 1 })
        }
        func drain() {
            let pending = work; work.removeAll()
            pending.forEach { $0.1() }
        }
    }

    func testCancelDropsPendingHardwareAndRestartHasFreshCadence() {
        let f = Fixture()
        f.submit(3); f.scheduler.reset(); f.drain()
        XCTAssertEqual(f.pulses, 0)
        f.submit(2)
        XCTAssertEqual(f.work.count, 2)
        XCTAssertEqual(f.work[0].0, 0, accuracy: 0.000001)
        XCTAssertEqual(f.work[1].0, 0.028, accuracy: 0.000001)
        f.drain(); XCTAssertEqual(f.pulses, 2)
    }

    func testDeviceOrContactInvalidationDropsHardwareAndFallback() {
        let f = Fixture()
        f.submit(); f.valid = false; f.drain()
        XCTAssertEqual(f.pulses, 0); XCTAssertTrue(f.main.isEmpty)
        f.valid = true; f.supported = false; f.submit(); f.drain()
        f.valid = false; f.main.forEach { $0() }
        XCTAssertEqual(f.fallbacks, 0)
    }

    func testResetAlsoInvalidatesQueuedSystemFallback() {
        let f = Fixture(); f.supported = false
        f.submit(); f.drain(); f.scheduler.reset()
        f.main.forEach { $0() }
        XCTAssertEqual(f.fallbacks, 0)
    }

    func testSupportedHardwareNeverFallsBackAndUnavailableHardwareDoes() {
        let f = Fixture(); f.submit(); f.drain()
        XCTAssertTrue(f.main.isEmpty)
        f.supported = false; f.submit(); f.drain()
        XCTAssertEqual(f.main.count, 1)
        f.main.forEach { $0() }
        XCTAssertEqual(f.fallbacks, 1)
    }

    func testBurstBacklogAndCountAreBounded() {
        let f = Fixture()
        for _ in 0..<100 { f.submit(100) }
        XCTAssertLessThanOrEqual(f.work.count, 7)
        XCTAssertTrue(f.work.allSatisfy { $0.0 < 0.168 })
        f.scheduler.reset(); f.work.removeAll()
        f.submit(100, rail: false); XCTAssertEqual(f.work.count, 12)
        f.submit(-1); XCTAssertEqual(f.work.count, 12)
    }

    func testLiveQueueRunsHardwareOffMainAndFallbackOnMain() {
        let done = expectation(description: "System feedback delivery")
        let scheduler = HapticPulseScheduler()
        scheduler.submit(count: 1, rail: true, valid: { true }, pulse: {
            XCTAssertFalse(Thread.isMainThread); return false
        }, fallback: {
            XCTAssertTrue(Thread.isMainThread); done.fulfill()
        })
        wait(for: [done], timeout: 5)
        scheduler.reset()
    }

    func testSchedulerReleasesWithPendingCallbacks() {
        var work: [() -> Void] = []
        var scheduler: HapticPulseScheduler? = HapticPulseScheduler(schedule: { _, operation in work.append(operation) })
        weak var released = scheduler
        scheduler?.submit(count: 1, rail: true, valid: { true }, pulse: { XCTFail("Released scheduler executed"); return true }, fallback: {})
        scheduler = nil; XCTAssertNil(released)
        work.forEach { $0() }
    }
}
