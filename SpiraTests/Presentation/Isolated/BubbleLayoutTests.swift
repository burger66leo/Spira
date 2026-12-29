import XCTest

final class BubbleLayoutTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)

    func testFixedArcRunsFromElevenToThreeOClock() {
        XCTAssertEqual(BubbleLayout.angle(for: 0), -120)
        XCTAssertEqual(BubbleLayout.angle(for: 2.5), -60)
        XCTAssertEqual(BubbleLayout.angle(for: 5), 0)
    }

    func testExpandedBubbleCentersStayNearCursor() {
        let center = CGPoint(x: BubbleLayout.panelSide / 2, y: BubbleLayout.panelSide / 2)
        for position in 0..<DialSelection.slotCount {
            let point = BubbleLayout.point(for: Double(position), reveal: 1)
            XCTAssertEqual(hypot(point.x - center.x, point.y - center.y),
                           RingAppearance.balanced.radius, accuracy: 0.001)
        }
        XCTAssertEqual(BubbleLayout.origin(pointer: CGPoint(x: 500, y: 400)),
                       CGPoint(x: 200, y: 100))
    }

    func testSelectedBubbleReturnsToCenterOnDismissal() {
        let start = BubbleLayout.point(for: 3, reveal: 1)
        let halfway = BubbleLayout.dismissedPoint(for: 3, reveal: 1,
                                                   closingPosition: 3, progress: 0.5)
        XCTAssertEqual(halfway.x, (start.x + BubbleLayout.center.x) / 2, accuracy: 0.001)
        XCTAssertEqual(halfway.y, (start.y + BubbleLayout.center.y) / 2, accuracy: 0.001)
        XCTAssertEqual(BubbleLayout.dismissedPoint(for: 3, reveal: 1,
                                                   closingPosition: 3, progress: 1), BubbleLayout.center)
    }

    func testLabelMovesAboveOnlyNearBottomEdge() {
        XCTAssertFalse(BubbleLayout.labelAbove(pointer: CGPoint(x: 500, y: 400), visibleFrame: screen))
        XCTAssertTrue(BubbleLayout.labelAbove(pointer: CGPoint(x: 500, y: 30), visibleFrame: screen))
    }

    func testAllPresetsKeepSelectedBubbleSeparatedFromItsNeighbors() {
        for style in RingAppearance.allCases {
            let first = BubbleLayout.point(for: 0, reveal: 1, appearance: style)
            let next = BubbleLayout.point(for: 1, reveal: 1, appearance: style)
            let distance = hypot(first.x - next.x, first.y - next.y)
            XCTAssertGreaterThan(distance, style.bubbleDiameter * 1.07 + 4)
            XCTAssertLessThan(style.radius, 150)
        }
    }
}
