import XCTest

final class RotationGestureRecognizerTests: XCTestCase {
    private func frame(_ angle: Double, time: Double, device: UInt = 1) -> TouchFrame {
        let radius = 0.12
        let x = cos(angle) * radius
        let y = sin(angle) * radius
        return TouchFrame(deviceID: device, time: time, fingers: [
            Finger(id: 1, x: 0.5 - x, y: 0.5 - y),
            Finger(id: 2, x: 0.5 + x, y: 0.5 + y)
        ])
    }
    private func anchoredFrame(_ angle: Double, time: Double) -> TouchFrame {
        TouchFrame(deviceID: 1, time: time, fingers: [
            Finger(id: 1, x: 0.38, y: 0.5),
            Finger(id: 2, x: 0.38 + 0.24 * cos(angle), y: 0.5 + 0.24 * sin(angle))
        ])
    }

    func testOneFingerCanPivotAroundStationaryFinger() {
        let recognizer = RotationGestureRecognizer()
        var activated = false
        for i in 0...25 {
            if case .activated? = recognizer.process(anchoredFrame(-Double(i) * .pi / 180,
                                                                   time: Double(i) * 0.01)) {
                activated = true
            }
        }
        XCTAssertTrue(activated)
        XCTAssertEqual(recognizer.process(TouchFrame(deviceID: 1, time: 0.26, fingers: [])),
                       .ended)
    }

    func testStationaryPivotFreezesPointerBeforeMenuOpens() {
        let recognizer = RotationGestureRecognizer()
        _ = recognizer.process(anchoredFrame(0, time: 0))
        XCTAssertNil(recognizer.process(anchoredFrame(-1 * .pi / 180, time: 0.01)))
        XCTAssertEqual(recognizer.process(anchoredFrame(-2 * .pi / 180, time: 0.02)),
                       .candidateReady(true))
        XCTAssertEqual(recognizer.process(TouchFrame(deviceID: 1, time: 0.03, fingers: [])),
                       .candidateReady(false))
    }

    func testSlowRotationCanActivate() {
        let recognizer = RotationGestureRecognizer()
        var activated = false
        for i in 0...30 {
            if case .activated? = recognizer.process(frame(-Double(i) * 0.2 * .pi / 180,
                                                       time: Double(i) * 0.01)) {
                activated = true
            }
        }
        XCTAssertTrue(activated)
    }

    func testStationaryFingerWithRadialMotionDoesNotActivate() {
        let recognizer = RotationGestureRecognizer()
        for i in 0...20 {
            let frame = TouchFrame(deviceID: 1, time: Double(i) * 0.01, fingers: [
                Finger(id: 1, x: 0.38, y: 0.5),
                Finger(id: 2, x: 0.62 + Double(i) * 0.004, y: 0.5)
            ])
            if let event = recognizer.process(frame) {
                XCTAssertEqual(event, .cancelled(.pinch))
            }
        }
        XCTAssertEqual(recognizer.state, .rejected)
    }

    func testFastActivationReportsFullAngularProgress() {
        let recognizer = RotationGestureRecognizer()
        for (index, angle) in [0.0, -0.04, -0.08].enumerated() {
            _ = recognizer.process(frame(angle, time: Double(index) * 0.01))
        }
        guard case .activated(let progress)? = recognizer.process(frame(-0.36, time: 0.03)) else {
            return XCTFail("Expected activation")
        }
        XCTAssertEqual(progress, -0.36, accuracy: 0.0001)
    }
    func testParallelScrollNeverActivates() {
        let recognizer = RotationGestureRecognizer()
        for i in 0...30 {
            let shift = Double(i) * 0.01
            let frame = TouchFrame(deviceID: 1, time: Double(i) * 0.01, fingers: [
                Finger(id: 1, x: 0.4, y: 0.4 + shift),
                Finger(id: 2, x: 0.6, y: 0.4 + shift)
            ])
            if let event = recognizer.process(frame) { XCTAssertEqual(event, .cancelled(.scroll)) }
        }
    }
    func testPinchWithSmallAngularDriftNeverOpensRing() {
        let recognizer = RotationGestureRecognizer()
        for i in 0...24 {
            let radius = 0.08 + Double(i) * 0.002
            let angle = Double(i) * 0.004
            let x = radius * cos(angle), y = radius * sin(angle)
            let frame = TouchFrame(deviceID: 1, time: Double(i) * 0.01, fingers: [
                Finger(id: 1, x: 0.5 - x, y: 0.5 - y),
                Finger(id: 2, x: 0.5 + x, y: 0.5 + y)
            ])
            if let event = recognizer.process(frame) { XCTAssertEqual(event, .cancelled(.pinch)) }
        }
        XCTAssertEqual(recognizer.state, .rejected)
    }

    func testPinchAfterRotationCancelsSelectionUntilLift() {
        for direction in [-1.0, 1.0] {
            let recognizer = RotationGestureRecognizer()
            for i in 0...25 {
                _ = recognizer.process(frame(-Double(i) * .pi / 180, time: Double(i) * 0.01))
            }
            guard case .active = recognizer.state else { return XCTFail("Expected active rotation") }
            let angle = -25.0 * .pi / 180
            var ended = false
            for i in 1...10 {
                let radius = 0.12 + direction * Double(i) * 0.01
                let x = radius * cos(angle), y = radius * sin(angle)
                let event = recognizer.process(TouchFrame(deviceID: 1, time: 0.25 + Double(i) * 0.01, fingers: [
                    Finger(id: 1, x: 0.5 - x, y: 0.5 - y),
                    Finger(id: 2, x: 0.5 + x, y: 0.5 + y)
                ]))
                if case .cancelled? = event {
                    XCTAssertEqual(event, .cancelled(.pinch))
                    ended = true
                }
            }
            XCTAssertTrue(ended)
            XCTAssertEqual(recognizer.state, .rejected)
            XCTAssertNil(recognizer.process(frame(-0.8, time: 0.36)))
            XCTAssertNil(recognizer.process(TouchFrame(deviceID: 1, time: 0.37, fingers: [])))
            XCTAssertEqual(recognizer.state, .idle)
        }
    }

    func testPinchReleasesCandidateFreezeBeforeActivation() {
        let recognizer = RotationGestureRecognizer()
        _ = recognizer.process(frame(0, time: 0))
        _ = recognizer.process(frame(-0.03, time: 0.01))
        XCTAssertEqual(recognizer.process(frame(-0.06, time: 0.02)), .candidateReady(true))
        var released = false
        for i in 1...4 {
            let radius = 0.12 + Double(i) * 0.01
            let x = radius * cos(-0.06), y = radius * sin(-0.06)
            let event = recognizer.process(TouchFrame(deviceID: 1, time: 0.02 + Double(i) * 0.01, fingers: [
                Finger(id: 1, x: 0.5 - x, y: 0.5 - y),
                Finger(id: 2, x: 0.5 + x, y: 0.5 + y)
            ]))
            if event == .cancelled(.pinch) { released = true }
        }
        XCTAssertTrue(released)
        XCTAssertEqual(recognizer.state, .rejected)
    }

    func testRightClickPressRejectsCurrentTouch() {
        let recognizer = RotationGestureRecognizer()
        _ = recognizer.process(frame(0, time: 0))
        let press = TouchFrame(deviceID: 1, time: 0.01, fingers: [
            Finger(id: 1, x: 0.38, y: 0.5, state: 5),
            Finger(id: 2, x: 0.62, y: 0.5)
        ])
        XCTAssertEqual(recognizer.process(press), .cancelled(.click))
        XCTAssertEqual(recognizer.state, .rejected)
        XCTAssertNil(recognizer.process(frame(-0.4, time: 0.02)))
    }

    func testMouseDownBeforeActivationRejectsTouch() {
        let recognizer = RotationGestureRecognizer()
        _ = recognizer.process(frame(0, time: 0))
        XCTAssertEqual(recognizer.cancel(.click), .cancelled(.click))
        XCTAssertEqual(recognizer.state, .rejected)
        XCTAssertNil(recognizer.process(frame(-0.3, time: 0.01)))
    }
    func testEarlyPointerFreezeReleasesOnScrollAndRejectsRestOfTouch() {
        let recognizer = RotationGestureRecognizer()
        _ = recognizer.process(frame(0, time: 0))
        _ = recognizer.process(frame(-0.03, time: 0.01))
        XCTAssertEqual(recognizer.process(frame(-0.06, time: 0.02)), .candidateReady(true))
        let translated = TouchFrame(deviceID: 1, time: 0.03, fingers: [
            Finger(id: 1, x: 0.5 - 0.12 * cos(-0.06), y: 0.62 - 0.12 * sin(-0.06)),
            Finger(id: 2, x: 0.5 + 0.12 * cos(-0.06), y: 0.62 + 0.12 * sin(-0.06))
        ])
        XCTAssertEqual(recognizer.process(translated), .cancelled(.scroll))
        XCTAssertEqual(recognizer.state, .rejected)
        XCTAssertNil(recognizer.process(frame(-0.4, time: 0.04)))
    }
    func testReverseToNeutralCancels() {
        let recognizer = RotationGestureRecognizer()
        for i in 0...30 { _ = recognizer.process(frame(-Double(i) * .pi / 180, time: Double(i) * 0.01)) }
        for i in (0...30).reversed() { _ = recognizer.process(frame(-Double(i) * .pi / 180, time: 0.31 + Double(30-i) * 0.01)) }
        XCTAssertEqual(recognizer.process(TouchFrame(deviceID: 1, time: 0.63, fingers: [])), .ended)
    }
}
