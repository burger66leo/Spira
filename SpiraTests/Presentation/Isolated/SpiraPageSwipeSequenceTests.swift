import XCTest

final class SpiraPageSwipeSequenceTests: XCTestCase {
    func testSwipeLocksVerticalAndWrongDirectionOutForEntireSequence() {
        for delta in [(CGFloat(3), CGFloat(12)), (-12, 1), (9, 8)] {
            var sequence = SpiraPageSwipeSequence()
            XCTAssertFalse(sequence.move(x: delta.0, y: delta.1, width: 400))
            XCTAssertFalse(sequence.move(x: 300, y: 0, width: 400))
            XCTAssertFalse(sequence.commits)
        }
    }
    func testSwipeThresholdReversalAndClamping() {
        var sequence = SpiraPageSwipeSequence()
        XCTAssertFalse(sequence.move(x: 3, y: 1, width: 400))
        XCTAssertTrue(sequence.move(x: 97, y: 0, width: 400))
        XCTAssertEqual(sequence.progress, 0.25)
        XCTAssertFalse(sequence.commits)
        XCTAssertTrue(sequence.move(x: 20, y: 100, width: 400))
        XCTAssertTrue(sequence.commits) // Direction stays horizontal after admission.
        XCTAssertTrue(sequence.move(x: -100, y: 0, width: 400))
        XCTAssertFalse(sequence.commits) // Reversing before release cancels the return.
        XCTAssertTrue(sequence.move(x: -100, y: 0, width: 400))
        XCTAssertEqual(sequence.progress, 0)
        XCTAssertTrue(sequence.move(x: 1000, y: 0, width: 400))
        XCTAssertEqual(sequence.progress, 1)
    }
}
