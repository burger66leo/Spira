import AppKit
import XCTest

@MainActor final class SettingsWorkspaceWindowTests: XCTestCase {
    private final class StatusMenuTarget: NSObject {
        var calls = 0
        @objc func openSettings(_ sender: Any?) { calls += 1 }
    }
    func testStatusMenuKeepsWindowCommandsWithoutFileOperations() throws {
        _ = NSApplication.shared
        let previous = LocalizationContext.language.languageIdentifier
        defer { LocalizationContext.language.languageIdentifier = previous }
        let target = StatusMenuTarget()
        for locale in ["zh-Hant", "en"] {
            LocalizationContext.language.languageIdentifier = locale
            let menu = NSMenu()
            SpiraStatusMenu.populate(menu, target: target,
                open: #selector(StatusMenuTarget.openSettings(_:)),
                about: #selector(StatusMenuTarget.openSettings(_:)),
                quit: #selector(StatusMenuTarget.openSettings(_:)))
            XCTAssertFalse(menu.autoenablesItems)
            XCTAssertEqual(menu.items.map(\.title), [String(localized: L10n.System.openSpira),
                String(localized: L10n.System.aboutSpira), "", String(localized: L10n.Settings.quitSpira)])
            XCTAssertTrue(menu.items.allSatisfy { $0.submenu == nil })
            menu.performActionForItem(at: 0)
        }
        XCTAssertEqual(target.calls, 2)
    }
    private func event(_ key: String, modifiers: NSEvent.ModifierFlags = .command) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers,
            timestamp: 0, windowNumber: 0, context: nil, characters: key,
            charactersIgnoringModifiers: key, isARepeat: false, keyCode: key == "q" ? 12 : 13))
    }
    private func window() -> SettingsWorkspaceWindow {
        _ = NSApplication.shared
        let window = SettingsWorkspaceWindow(contentRect: .init(x: 0, y: 0, width: 240, height: 120),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }
    func testCloseCommandClosesWindowWithoutQuittingApplication() throws {
        let window = window()
        var quits = 0
        window.quitApplication = { quits += 1 }
        window.orderFront(nil)
        defer { window.close() }
        XCTAssertTrue(window.isVisible)
        XCTAssertTrue(window.performKeyEquivalent(with: try event("w")))
        XCTAssertFalse(window.isVisible)
        XCTAssertEqual(quits, 0)
    }
    func testQuitCommandRoutesToOwnerAndRejectsOtherModifierCombinations() throws {
        let window = window()
        defer { window.close() }
        var quits = 0
        window.quitApplication = { quits += 1 }
        XCTAssertTrue(window.performKeyEquivalent(with: try event("q")))
        XCTAssertEqual(quits, 1)
        for flags: NSEvent.ModifierFlags in [[], .control, [.command, .shift], [.command, .option], [.command, .control]] {
            XCTAssertFalse(window.performKeyEquivalent(with: try event("q", modifiers: flags)))
        }
        XCTAssertEqual(quits, 1)
    }
    func testShortcutRecordingConsumesWindowCommandsBeforeFallback() throws {
        let window = window()
        defer { window.close() }
        let recorder = ShortcutKeyCapture.RecorderView(frame: .init(x: 0, y: 0, width: 240, height: 32))
        recorder.recording = true
        var captured: [String] = []
        recorder.capture = { captured.append($0.display) }
        window.contentView = recorder
        window.makeFirstResponder(recorder)
        var quits = 0
        window.quitApplication = { quits += 1 }
        XCTAssertTrue(window.performKeyEquivalent(with: try event("q")))
        XCTAssertTrue(window.performKeyEquivalent(with: try event("w")))
        XCTAssertEqual(captured, ["⌘Q", "⌘W"])
        XCTAssertEqual(quits, 0)
    }
}


@MainActor final class SettingsSliderTests: XCTestCase {
    func testDraggingQuantizesFromLowerBoundWithoutTicks() {
        let slider = SpiraSlider.NativeSlider()
        slider.minValue = 0.03; slider.maxValue = 0.23; slider.step = 0.05
        var received = 0.0
        slider.changed = { received = $0 }
        slider.doubleValue = 0.107
        slider.commitValue()
        XCTAssertEqual(received, 0.13, accuracy: 0.000001)
        XCTAssertEqual(slider.doubleValue, received)
        XCTAssertEqual(slider.numberOfTickMarks, 0)
        XCTAssertTrue(slider.isContinuous)
    }

    func testKeyboardAndAccessibilityUseConfiguredStepAndClampAtBounds() throws {
        let slider = SpiraSlider.NativeSlider()
        slider.minValue = 0; slider.maxValue = 64; slider.step = 2; slider.doubleValue = 8
        let right = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
            isARepeat: false, keyCode: 124))
        slider.keyDown(with: right)
        XCTAssertEqual(slider.doubleValue, 10)
        XCTAssertTrue(slider.accessibilityPerformDecrement())
        XCTAssertEqual(slider.doubleValue, 8)
        slider.doubleValue = 64
        XCTAssertTrue(slider.accessibilityPerformIncrement())
        XCTAssertEqual(slider.doubleValue, 64)
        slider.doubleValue = 0
        XCTAssertTrue(slider.accessibilityPerformDecrement())
        XCTAssertEqual(slider.doubleValue, 0)
    }

    func testContinuousAndDisabledControlsPreserveTheirSemantics() {
        let slider = SpiraSlider.NativeSlider()
        var changes = 0
        slider.changed = { _ in changes += 1 }
        slider.minValue = 0; slider.maxValue = 1; slider.doubleValue = 0.1234
        XCTAssertEqual(changes, 0) // Programmatic progress updates are not user edits.
        slider.commitValue()
        XCTAssertEqual(slider.doubleValue, 0.1234, accuracy: 0.000001)
        slider.isEnabled = false
        XCTAssertFalse(slider.accessibilityPerformIncrement())
        XCTAssertFalse(slider.accessibilityPerformDecrement())
        slider.commitValue()
        XCTAssertEqual(changes, 1)
    }
}


extension SettingsSliderTests {
    func testSignedSimulationAndQuarterPointCalibrationKeepTheirSteps() {
        let slider = SpiraSlider.NativeSlider()
        slider.minValue = -1; slider.maxValue = 1; slider.step = 0.01
        slider.doubleValue = -0.346; slider.commitValue()
        XCTAssertEqual(slider.doubleValue, -0.35, accuracy: 0.000001)
        XCTAssertTrue(slider.accessibilityPerformIncrement())
        XCTAssertEqual(slider.doubleValue, -0.34, accuracy: 0.000001)
        slider.minValue = 0; slider.maxValue = 3; slider.step = 0.25
        slider.doubleValue = 1.13; slider.commitValue()
        XCTAssertEqual(slider.doubleValue, 1.25)
        XCTAssertTrue(slider.accessibilityPerformDecrement())
        XCTAssertEqual(slider.doubleValue, 1)
    }
}
