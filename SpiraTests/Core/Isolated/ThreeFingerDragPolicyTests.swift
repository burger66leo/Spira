import XCTest

final class ThreeFingerDragPolicyTests: XCTestCase {
    private func frame(_ count: Int, _ time: Double, device: UInt = 1, timeout: Bool = false) -> TouchFrame {
        .init(deviceID: device, time: time,
              fingers: (0..<count).map { Finger(id: Int32($0), x: 0.5, y: 0.5) },
              isTimeout: timeout, rawContactCount: count)
    }

    func testExactlyThreeContactsReleaseOnce() {
        var detector = ThreeFingerDragRelease()
        detector.setEnabled(true)
        for count in [3, 3, 2, 1] {
            XCTAssertFalse(detector.process(frame(count, Double(4 - count) * 0.01), claimedBySpira: false))
        }
        XCTAssertTrue(detector.process(frame(0, 0.1), claimedBySpira: false))
        XCTAssertFalse(detector.process(frame(0, 0.11), claimedBySpira: false))
    }

    func testPeakCountMustBeExactlyThree() {
        for peak in [1, 2, 4, 5] {
            var detector = ThreeFingerDragRelease(); detector.setEnabled(true)
            XCTAssertFalse(detector.process(frame(peak, 1), claimedBySpira: false))
            XCTAssertFalse(detector.process(frame(3, 1.01), claimedBySpira: false))
            XCTAssertEqual(detector.process(frame(0, 1.02), claimedBySpira: false), peak < 3)
        }
    }

    func testRawHardwareCountRejectsFilteredFourFingerContact() {
        var detector = ThreeFingerDragRelease(); detector.setEnabled(true)
        var filtered = frame(3, 1); filtered.rawContactCount = 4
        XCTAssertFalse(detector.process(filtered, claimedBySpira: false))
        XCTAssertFalse(detector.process(frame(0, 1.01), claimedBySpira: false))
    }

    func testLiftStatesWaitForActualEmptyHardwareFrame() {
        var detector = ThreeFingerDragRelease(); detector.setEnabled(true)
        _ = detector.process(frame(3, 1), claimedBySpira: false)
        let lifted = TouchFrame(deviceID: 1, time: 1.01,
            fingers: (0..<3).map { Finger(id: Int32($0), x: 0.5, y: 0.5, state: 5) }, rawContactCount: 3)
        XCTAssertFalse(detector.process(lifted, claimedBySpira: false))
        XCTAssertTrue(detector.process(frame(0, 1.02), claimedBySpira: false))
    }

    func testTimeoutAndDelayedOrBackwardReleaseRejectUntilRealEmptyFrame() {
        for terminal in [frame(0, 1.3, timeout: true), frame(0, 1.4), frame(0, 0.9)] {
            var detector = ThreeFingerDragRelease(); detector.setEnabled(true)
            _ = detector.process(frame(3, 1), claimedBySpira: false)
            XCTAssertFalse(detector.process(terminal, claimedBySpira: false))
            if terminal.isTimeout {
                _ = detector.process(frame(3, 1.31), claimedBySpira: false)
                XCTAssertFalse(detector.process(frame(0, 1.32), claimedBySpira: false))
            }
            _ = detector.process(frame(3, 2), claimedBySpira: false)
            XCTAssertTrue(detector.process(frame(0, 2.01), claimedBySpira: false))
        }
    }

    func testEnableAndDisableDuringContactNeverAcquireHeldFingers() {
        var detector = ThreeFingerDragRelease()
        _ = detector.process(frame(3, 1), claimedBySpira: false)
        detector.setEnabled(true)
        XCTAssertFalse(detector.process(frame(0, 1.01), claimedBySpira: false))
        _ = detector.process(frame(3, 2), claimedBySpira: false)
        detector.setEnabled(false); detector.setEnabled(true)
        XCTAssertFalse(detector.process(frame(0, 2.01), claimedBySpira: false))
        _ = detector.process(frame(3, 3), claimedBySpira: false)
        XCTAssertTrue(detector.process(frame(0, 3.01), claimedBySpira: false))
    }

    func testClaimedContactStaysRejectedAfterSpiraReleasesItsPolicy() {
        var detector = ThreeFingerDragRelease(); detector.setEnabled(true)
        _ = detector.process(frame(1, 1), claimedBySpira: true)
        _ = detector.process(frame(3, 1.01), claimedBySpira: false)
        XCTAssertFalse(detector.process(frame(0, 1.02), claimedBySpira: false))
    }

    func testDevicesAreIndependentAndReleaseCooldownIsGlobal() {
        var detector = ThreeFingerDragRelease(); detector.setEnabled(true)
        _ = detector.process(frame(3, 1), claimedBySpira: false)
        _ = detector.process(frame(4, 1.01, device: 2), claimedBySpira: false)
        XCTAssertTrue(detector.process(frame(0, 1.02), claimedBySpira: false))
        XCTAssertFalse(detector.process(frame(0, 1.03, device: 2), claimedBySpira: false))
        _ = detector.process(frame(3, 1.04, device: 2), claimedBySpira: false)
        XCTAssertFalse(detector.process(frame(0, 1.05, device: 2), claimedBySpira: false))
        _ = detector.process(frame(3, 1.1, device: 2), claimedBySpira: false)
        XCTAssertTrue(detector.process(frame(0, 1.11, device: 2), claimedBySpira: false))
    }

    func testSessionResetDiscardsOldPeak() {
        var detector = ThreeFingerDragRelease(); detector.setEnabled(true)
        _ = detector.process(frame(3, 1), claimedBySpira: false)
        detector.reset(); detector.setEnabled(true)
        XCTAssertFalse(detector.process(frame(0, 1.01), claimedBySpira: false))
    }

    func testStaggeredThreeFingerArrivalIsNotClaimedByIdleDial() {
        let engine = InteractionEngine()
        var detector = ThreeFingerDragRelease(); detector.setEnabled(true)
        for (index, count) in [1, 2, 3, 2, 1, 0].enumerated() {
            let sample = frame(count, 1 + Double(index) * 0.01)
            let wasClaimed = engine.claimsNativeInput
            _ = engine.process(sample, interceptionReady: true, profile: { nil })
            XCTAssertFalse(engine.claimsNativeInput)
            XCTAssertEqual(detector.process(sample, claimedBySpira: wasClaimed || engine.claimsNativeInput), count == 0)
        }
    }

}
