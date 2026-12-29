import XCTest
import CoreGraphics

final class ThreeFingerDragReleaseTests: XCTestCase {
    func testNativeReleaseAdmissionRespectsPointerSuppressionAndSwallowedDown() throws {
        let suppressor = ScrollSuppressor(freezePreference: { true }, cursorPosition: { .zero }, moveCursor: { _ in })
        var posts = 0
        XCTAssertFalse(suppressor.releaseNativeDragIfUnclaimed(valid: { false }, post: { posts += 1 }))
        suppressor.setPolicy(.init(pointerFrozen: true))
        XCTAssertFalse(suppressor.releaseNativeDragIfUnclaimed(valid: { true }, post: { posts += 1 }))
        suppressor.setPolicy(.init(suppress: true))
        XCTAssertFalse(suppressor.releaseNativeDragIfUnclaimed(valid: { true }, post: { posts += 1 }))
        XCTAssertTrue(suppressor.swallow(.leftMouseDown, try XCTUnwrap(CGEvent(source: nil))))
        suppressor.setPolicy(.init())
        XCTAssertFalse(suppressor.releaseNativeDragIfUnclaimed(valid: { true }, post: { posts += 1 }))
        XCTAssertTrue(suppressor.swallow(.leftMouseUp, try XCTUnwrap(CGEvent(source: nil))))
        XCTAssertTrue(suppressor.releaseNativeDragIfUnclaimed(valid: { true }, post: { posts += 1 }))
        XCTAssertEqual(posts, 1)
    }
}
