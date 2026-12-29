import Foundation
import XCTest

final class WindowDestinationMotionTests: XCTestCase {
    func testMotionHasExactEndpointsAndNoOvershoot() {
        let start = CGRect(x: 0, y: 0, width: 200, height: 100)
        let end = CGRect(x: 500, y: 300, width: 600, height: 400)
        let motion = WindowDestinationMotion(from: start, to: end, startedAt: 10)
        XCTAssertEqual(motion.frame(at: 9), start)
        XCTAssertEqual(motion.frame(at: 11), end)
        let middle = motion.frame(at: 10.08)
        XCTAssertEqual(middle.minX, 437.5, accuracy: 0.001)
        XCTAssertGreaterThan(middle.width, start.width)
        XCTAssertLessThan(middle.width, end.width)
    }
}
