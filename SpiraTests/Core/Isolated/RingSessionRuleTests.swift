import XCTest

final class RingSessionRuleTests: XCTestCase {
    private var fiveActionDial: ResolvedDial {
        let actions = ["default.finder", "default.terminal", "default.screenshot", "window.leftThird", "window.leftHalf"].map {
            SpiraAction(id: $0, name: $0, icon: "link", configuration: .openURL("https://example.com/" + $0))
        }
        return .init(configuration: .init(actionIDs: actions.map(\.id)), actions: actions)
    }

    func testMirroredRotationPreservesOrderAndDetentsForEveryMenuSize() {
        for count in 1...5 {
            let dial = ResolvedDial(configuration: .init(actionIDs: Array(fiveActionDial.actions.prefix(count).map(\.id))),
                                    actions: Array(fiveActionDial.actions.prefix(count)))
            let right = RingSession(dial: dial)
            let left = RingSession(dial: dial, handedness: .left)
            for step in 1...count {
                let rotation = RotationSettings.activationRadians + RotationSettings.referenceTravelRadians * Double(step) / Double(count)
                XCTAssertEqual(right.select(progress: -rotation), left.select(progress: rotation))
                XCTAssertEqual(left.selectedIndex, step - 1)
                XCTAssertEqual(left.selectedItem?.id, right.selectedItem?.id)
                XCTAssertEqual(left.dialTravel, right.dialTravel)
                XCTAssertEqual(left.snapshot.handedness, .left)
            }
            XCTAssertEqual(left.select(progress: 0), count)
            XCTAssertNil(left.selectedIndex)
            left.select(progress: -1)
            XCTAssertNil(left.selectedIndex)
        }
    }

    func testClockwiseSelectionKeepsCrossedDetentsAfterGeometrySeparation() {
        let session = RingSession(dial: fiveActionDial)
        var ticks = 0, selected: [Int] = []
        for i in 4...28 {
            ticks += session.select(progress: -Double(i) * .pi / 180)
            if let index = session.selectedIndex, selected.last != index { selected.append(index) }
        }
        XCTAssertEqual(selected, [0, 1]); XCTAssertEqual(ticks, 2)
    }

    func testCounterclockwiseAndReturnToNeutralHaveNoSelection() {
        let session = RingSession(dial: fiveActionDial)
        for i in 0...28 { _ = session.select(progress: Double(i) * .pi / 180); XCTAssertNil(session.selectedIndex) }
        _ = session.select(progress: -0.5); XCTAssertNotNil(session.selectedIndex)
        _ = session.select(progress: 0); XCTAssertNil(session.selectedIndex)
    }

    func testSensitivityControlsMenuQuantizationAndFastMotionKeepsCrossings() {
        let session = RingSession(dial: fiveActionDial, sensitivity: 56.0 / 116.0)
        _ = session.select(progress: -60 * .pi / 180)
        XCTAssertEqual(session.selectedIndex, 1)
        let fast = RingSession(dial: fiveActionDial)
        XCTAssertEqual(fast.select(progress: -0.36), 1)
        XCTAssertEqual(fast.selectedIndex, 0)
    }

    func testBubbleCentersSelectMatchingActionsAndReturnToCancel() {
        for count in 1...5 {
            let actions = Array(fiveActionDial.actions.prefix(count))
            let dial = ResolvedDial(configuration: .init(actionIDs: actions.map(\.id)), actions: actions)
            let session = RingSession(dial: dial)
            for position in 1...count {
                let rotation = -(RotationSettings.activationRadians + RotationSettings.referenceTravelRadians * Double(position) / Double(count))
                XCTAssertEqual(session.select(progress: rotation), 1)
                XCTAssertEqual(session.selectedIndex, position - 1)
                XCTAssertEqual(session.dialPhase, Double(position), accuracy: 0.0001)
            }
            XCTAssertEqual(session.select(progress: 0), count)
            XCTAssertNil(session.selectedIndex)
        }
    }

    func testSensitivityClampsInvalidGainAndScalesTravel() {
        XCTAssertEqual(RotationSettings.clamped(.nan), 1)
        XCTAssertEqual(RotationSettings.clamped(.infinity), 1)
        XCTAssertEqual(RotationSettings.clamped(0), RotationSettings.minimumSensitivity)
        XCTAssertEqual(RotationSettings.clamped(2), RotationSettings.maximumSensitivity)
        let angle = -20.0 * Double.pi / 180
        XCTAssertEqual(RotationSettings.travel(for: angle, sensitivity: 1.2),
                       RotationSettings.travel(for: angle, sensitivity: 0.6) * 2, accuracy: 0.0001)
        XCTAssertEqual(RotationSettings.travel(for: -RotationSettings.activationRadians, sensitivity: 1), 0)
    }
}
