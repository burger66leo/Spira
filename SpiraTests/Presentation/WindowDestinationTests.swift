import AppKit
import XCTest

final class WindowDestinationTests: XCTestCase {
    @MainActor func testRetargetReusesPanelAndHideReleasesViewAndTimer() async throws {
        var now = 0.0
        let controller = NativeWindowDestinationController(clock: { now })
        let start = CGRect(x: 100, y: 100, width: 200, height: 200)
        let end = CGRect(x: 300, y: 200, width: 500, height: 300)
        controller.show(frame: start, displayID: 1, reduceMotion: false)
        weak var panel = controller.debugPanel
        weak var content = controller.debugPanel?.contentView
        XCTAssertFalse(controller.isAnimating)
        controller.show(frame: end, displayID: 1, reduceMotion: false)
        XCTAssertTrue(controller.isAnimating)
        XCTAssertTrue(controller.debugHasTimer)
        now = 0.08
        try await Task.sleep(for: .milliseconds(30))
        let interrupted = try XCTUnwrap(panel?.frame)
        XCTAssertGreaterThan(interrupted.minX, start.minX)
        XCTAssertLessThan(interrupted.minX, end.minX)
        controller.show(frame: start, displayID: 1, reduceMotion: false)
        XCTAssertTrue(controller.debugPanel === panel)
        XCTAssertEqual(panel?.frame, interrupted) // Retarget starts from the drawn frame.
        now = 0.3
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(panel?.frame, start)
        XCTAssertFalse(controller.isAnimating)
        XCTAssertFalse(controller.debugHasTimer)
        controller.hide()
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertNil(controller.debugPanel)
        XCTAssertNil(content)
        XCTAssertNil(panel)
        XCTAssertFalse(controller.debugHasTimer)
    }

    @MainActor func testSameTargetDoesNotRestartAndAccessibilityOrDisplayChangeSnaps() {
        let controller = NativeWindowDestinationController()
        let a = CGRect(x: 100, y: 100, width: 200, height: 200)
        let b = CGRect(x: 300, y: 200, width: 500, height: 300)
        controller.show(frame: a, displayID: 1, reduceMotion: false)
        controller.show(frame: b, displayID: 1, reduceMotion: false)
        controller.show(frame: b, displayID: 1, reduceMotion: true)
        XCTAssertEqual(controller.debugPanel?.frame, b)
        XCTAssertFalse(controller.debugHasTimer)
        controller.show(frame: b, displayID: 1, reduceMotion: false)
        XCTAssertFalse(controller.isAnimating)
        controller.show(frame: a, displayID: 2, reduceMotion: false)
        XCTAssertEqual(controller.debugPanel?.frame, a)
        XCTAssertFalse(controller.isAnimating)
        controller.show(frame: b, displayID: 2, reduceMotion: false)
        XCTAssertTrue(controller.isAnimating)
        controller.show(frame: b, displayID: 3, reduceMotion: false)
        XCTAssertEqual(controller.debugPanel?.frame, b)
        XCTAssertFalse(controller.debugHasTimer)
        controller.hide()
    }

    @MainActor func testRepeatedFullscreenSizedPreviewsReleaseObjectsAndMeasureFootprint() async throws {
        let controller = NativeWindowDestinationController()
        let full = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let small = full.insetBy(dx: full.width * 0.25, dy: full.height * 0.25)
        func cycle() async throws {
            autoreleasepool {
                controller.show(frame: full, displayID: 1, reduceMotion: false)
            }
            try await Task.sleep(for: .milliseconds(30))
            controller.show(frame: small, displayID: 1, reduceMotion: false)
            try await Task.sleep(for: .milliseconds(30))
            autoreleasepool {
                controller.hide()
            }
        }
        for _ in 0..<3 { try await cycle() }
        try await Task.sleep(for: .milliseconds(200))
        let baseline = try XCTUnwrap(ProcessFootprint.read())
        var samples: [UInt64] = []
        var visibleSamples: [UInt64] = []
        for _ in 0..<30 {
            weak var panel: NSPanel?
            weak var view: NSView?
            autoreleasepool {
                controller.show(frame: full, displayID: 1, reduceMotion: false)
                panel = controller.debugPanel; view = panel?.contentView
            }
            try await Task.sleep(for: .milliseconds(30))
            visibleSamples.append(try XCTUnwrap(ProcessFootprint.read()))
            controller.show(frame: small, displayID: 1, reduceMotion: false)
            try await Task.sleep(for: .milliseconds(30))
            autoreleasepool { controller.hide() }
            try await Task.sleep(for: .milliseconds(20))
            XCTAssertNil(panel); XCTAssertNil(view)
            XCTAssertFalse(controller.debugHasTimer)
            samples.append(try XCTUnwrap(ProcessFootprint.read()))
        }
        try await Task.sleep(for: .milliseconds(300))
        let final = try XCTUnwrap(ProcessFootprint.read())
        let report: [String: Any] = ["environment": "unhosted-XCTest-passive-panel",
            "warmupCycles": 3, "cycles": 30, "baselineBytes": baseline,
            "samplesBytes": samples, "finalBytes": final,
            "visibleSamplesBytes": visibleSamples,
            "growthBytes": Int64(final) - Int64(baseline),
            "limitations": "Test process only; not production or WindowServer/GPU memory."]
        let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        attachment.name = "destination-panel-memory"; attachment.lifetime = .keepAlways; add(attachment)
        print("Destination panel memory: baseline=\(baseline), peakVisible=\(visibleSamples.max() ?? baseline), final=\(final), growth=\(Int64(final) - Int64(baseline)) bytes; 30 released panels/views, no timers.")
    }
}
