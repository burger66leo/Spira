import AppKit
import XCTest
import SpiraExtensionKit

final class ShortcutRecorderTests: XCTestCase {
    @MainActor func testRecorderConsumesCommandEquivalentAndEscapeWithoutChangingTheSavedShortcut() throws {
        _ = NSApplication.shared
        let view = ShortcutKeyCapture.RecorderView(frame: .init(x: 0, y: 0, width: 240, height: 32))
        var saved = ShortcutSpec(keyCode: 48, modifiers: [.control], display: "⌃⇥")
        var state = ShortcutRecordingState()
        view.cancel = { state.cancel() }
        view.capture = { if state.capture($0) { saved = $0 } }
        defer { view.capture = { _ in }; view.cancel = {} }
        let command = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
            timestamp: 0, windowNumber: 0, context: nil, characters: "q", charactersIgnoringModifiers: "q", isARepeat: false, keyCode: 12))
        XCTAssertFalse(view.performKeyEquivalent(with: command))
        XCTAssertEqual(saved.keyCode, 48)
        state.begin(); view.recording = true
        XCTAssertTrue(view.performKeyEquivalent(with: command))
        XCTAssertEqual(saved.keyCode, 12); XCTAssertEqual(saved.modifiers, [.command]); XCTAssertEqual(saved.display, "⌘Q")
        state.begin()
        let escape = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0.1, windowNumber: 0, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
        view.keyDown(with: escape)
        XCTAssertFalse(state.recording); XCTAssertEqual(saved.keyCode, 12)
        state.begin(); _ = view.resignFirstResponder()
        XCTAssertFalse(state.recording); XCTAssertEqual(saved.keyCode, 12)
    }
}
