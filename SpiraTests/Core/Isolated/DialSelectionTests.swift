import XCTest

final class DialSelectionTests: XCTestCase {
    func testCancelStartsFiveClockwiseActions() {
        XCTAssertNil(DialSelection.actionIndex(for: 0))
        XCTAssertEqual(DialSelection.actionIndex(for: 1), 0)
        XCTAssertEqual(DialSelection.actionIndex(for: 4), 3)
        XCTAssertEqual(DialSelection.actionIndex(for: 5), 4)
        XCTAssertNil(DialSelection.actionIndex(for: -1))
        XCTAssertEqual(DialSelection.actionIndex(for: 7), 4)
        XCTAssertEqual(DialSelection.position(forAction: 3), 4)
    }

    func testSelectionUsesContinuousPhase() {
        let activation = 4 * Double.pi / 180
        let stepAngle = 56 * Double.pi / 180 / Double(DialSelection.maxStep)
        let angle = -(activation + 2 * stepAngle)
        let travel = RotationSettings.travel(for: angle, sensitivity: 1)
        let phase = DialSelection.phase(for: travel, actionCount: 5)
        XCTAssertEqual(phase, 2, accuracy: 0.0001)
        XCTAssertEqual(DialSelection.actionIndex(for: DialSelection.step(for: phase)), 1)
        XCTAssertNil(DialSelection.actionIndex(for: DialSelection.step(for: -phase)))
    }
}
