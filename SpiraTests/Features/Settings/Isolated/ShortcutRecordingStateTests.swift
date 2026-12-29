import XCTest
import SpiraExtensionKit

final class ShortcutRecordingStateTests: XCTestCase {
    func testShortcutRecorderRequiresExplicitRecordingAndRetainsStateOnInvalidInput() {
        var state = ShortcutRecordingState()
        let valid = ShortcutSpec(keyCode: 48, modifiers: [.control], display: "⌃⇥")
        XCTAssertFalse(state.capture(valid))
        state.begin()
        XCTAssertFalse(state.capture(.init(keyCode: 128, modifiers: [], display: "A")))
        XCTAssertTrue(state.recording); XCTAssertTrue(state.invalid)
        XCTAssertFalse(state.capture(.init(keyCode: 55, modifiers: [.command], display: "⌘")))
        XCTAssertFalse(state.capture(.init(keyCode: 48, modifiers: [.control, .control], display: "⌃⇥")))
        XCTAssertTrue(state.capture(valid))
        XCTAssertFalse(state.recording); XCTAssertFalse(state.invalid)
        state.begin(); state.cancel()
        XCTAssertFalse(state.capture(valid))
    }
}
