import ApplicationServices
import XCTest
import SpiraExtensionKit

final class NativeWindowEngineTests: XCTestCase {
    final class Fixture {
        var target = NativeWindowTarget(pid: 42, launchDate: Date(timeIntervalSince1970: 100), element: nil)
        var focused: NativeWindowTarget?
        var frames: [UUID: CGRect] = [:]
        var permission = true
        var writable = true
        var writes = 0
        var failWriteAt: Int?
        var minimumWidth: CGFloat = 0
        var afterWrite: (() -> Void)?
        var fullScreen = false
        var fullScreenSupported = true
        var fullScreenWrites = 0
        var beforeFullScreen: CGRect?
        var onWait: (() -> Void)?
        var now: TimeInterval = 0
        let original = CGRect(x: 100, y: 100, width: 600, height: 500)
        let display = WindowGeometry.Display(id: 1, frame: CGRect(x: 0, y: 0, width: 1200, height: 1000),
            visibleFrame: CGRect(x: 0, y: 25, width: 1200, height: 925), scale: 2)
        init() { focused = target; frames[target.fixtureID] = original }
        lazy var access = NativeWindowAccess(permitted: { self.permission }, foregroundPID: { self.focused?.pid },
            focused: { pid in self.focused?.pid == pid ? self.focused : nil },
            frame: { self.frames[$0.fixtureID] }, writable: { _ in self.writable && !self.fullScreen },
            size: { target, size in
                self.writes += 1
                guard self.failWriteAt != self.writes, var frame = self.frames[target.fixtureID] else { return false }
                frame.size = CGSize(width: max(size.width, self.minimumWidth), height: size.height)
                self.frames[target.fixtureID] = frame; self.afterWrite?(); return true
            }, position: { target, origin in
                self.writes += 1
                guard self.failWriteAt != self.writes, var frame = self.frames[target.fixtureID] else { return false }
                frame.origin = origin; self.frames[target.fixtureID] = frame; self.afterWrite?(); return true
            }, fullScreen: { _ in self.fullScreen }, fullScreenWritable: { _ in self.fullScreenSupported },
            setFullScreen: { target, enabled in
                self.fullScreenWrites += 1
                if enabled { self.beforeFullScreen = self.frames[target.fixtureID] }
                self.fullScreen = enabled
                self.frames[target.fixtureID] = enabled ? self.display.frame : self.beforeFullScreen ?? self.original
                return true
            })
        lazy var engine = NativeWindowEngine(access: access, historyLimit: 2, clock: { self.now }, wait: { interval in self.now += interval; self.onWait?() })
        func run(_ command: ExtensionWindowCommand, valid: @escaping () -> Bool = { true }) -> NativeWindowEngine.Outcome {
            engine.execute(.command(command), target: target, displays: [display], deadline: engine.clock() + NativeWindowEngine.executionTimeout(.command(command)), valid: valid)
        }
    }
    func testCustomPreviewPlacementAndRestoreShareCapturedBaseline() throws {
        let f = Fixture()
        let request = NativeWindowRequest.layout(.init(width: 0.65, height: 0.85, horizontal: .right, vertical: .bottom, margin: 16))
        let destination = try XCTUnwrap(WindowGeometry.frame(for: request, display: f.display))
        XCTAssertEqual(f.engine.preview(request, target: f.target, displays: [f.display], deadline: f.engine.clock() + NativeWindowEngine.previewTimeout, valid: { true }), .destination(destination))
        XCTAssertEqual(f.writes, 0); XCTAssertTrue(f.engine.history.isEmpty)
        XCTAssertEqual(f.engine.execute(request, target: f.target, displays: [f.display], deadline: f.engine.clock() + NativeWindowEngine.executionTimeout(request), valid: { true }), .success)
        XCTAssertEqual(f.frames[f.target.fixtureID], destination)
        XCTAssertEqual(f.run(.leftHalf), .success)
        XCTAssertEqual(f.run(.restore), .success)
        XCTAssertEqual(f.frames[f.target.fixtureID], f.original)
        XCTAssertTrue(f.engine.history.isEmpty)
    }
    func testConstrainedCustomLayoutKeepsInsetAlignmentAndCanRestore() {
        let f = Fixture(); f.minimumWidth = 900
        let request = NativeWindowRequest.layout(.init(width: 0.5, horizontal: .right, margin: 16))
        XCTAssertEqual(f.engine.execute(request, target: f.target, displays: [f.display], deadline: f.engine.clock() + NativeWindowEngine.executionTimeout(request), valid: { true }), .constrained)
        XCTAssertEqual(f.frames[f.target.fixtureID]?.maxX, f.display.visibleFrame.maxX - 16)
        f.minimumWidth = 0
        XCTAssertEqual(f.run(.restore), .success)
        XCTAssertEqual(f.frames[f.target.fixtureID], f.original)
        f.fullScreen = true
        let writes = f.writes
        XCTAssertEqual(f.engine.preview(request, target: f.target, displays: [f.display], deadline: f.engine.clock() + NativeWindowEngine.previewTimeout, valid: { true }), .unavailable)
        XCTAssertEqual(f.engine.execute(request, target: f.target, displays: [f.display], deadline: f.engine.clock() + NativeWindowEngine.executionTimeout(request), valid: { true }), .unsupported)
        XCTAssertEqual(f.writes, writes)
    }

    func testDestinationPreviewMatchesEveryLayoutWithoutWritingOrCreatingHistory() {
        for command in ExtensionWindowCommand.allCases where command != .restore && !command.isFullScreenTransition {
            let f = Fixture()
            let destination = WindowGeometry.frame(for: command, display: f.display, currentWindow: f.original)!
            XCTAssertEqual(f.engine.preview(.command(command), target: f.target, displays: [f.display], deadline: f.engine.clock() + NativeWindowEngine.previewTimeout, valid: { true }), .destination(destination))
            XCTAssertEqual(f.writes, 0)
            XCTAssertTrue(f.engine.history.isEmpty)
            XCTAssertEqual(f.frames[f.target.fixtureID], f.original)
            XCTAssertEqual(f.run(command), .success)
            XCTAssertEqual(f.frames[f.target.fixtureID], destination)
        }
    }
    func testCenterWritesOnlyPositionAndRetainsOriginalRestoreBaseline() {
        let f = Fixture()
        XCTAssertEqual(f.run(.center), .success)
        XCTAssertEqual(f.writes, 1)
        XCTAssertEqual(f.frames[f.target.fixtureID]?.size, f.original.size)
        XCTAssertEqual(f.engine.preview(.command(.restore), target: f.target, displays: [f.display], deadline: f.engine.clock() + NativeWindowEngine.previewTimeout, valid: { true }), .destination(f.original))
        XCTAssertEqual(f.run(.centerHalf), .success)
        let size = f.frames[f.target.fixtureID]!.size
        let writes = f.writes
        XCTAssertEqual(f.run(.center), .success)
        XCTAssertEqual(f.writes, writes + 1)
        XCTAssertEqual(f.frames[f.target.fixtureID]?.size, size)
        XCTAssertEqual(f.run(.restore), .success)
        XCTAssertEqual(f.frames[f.target.fixtureID], f.original)
    }

    func testFullScreenTransitionsAreIdempotentAndRestoreTheOriginalDesktopBaseline() {
        let f = Fixture()
        XCTAssertEqual(f.run(.fillScreen), .success)
        let desktop = f.frames[f.target.fixtureID]
        let writes = f.writes
        XCTAssertEqual(f.engine.preview(.command(.enterFullScreen), target: f.target, displays: [f.display], deadline: f.engine.clock() + NativeWindowEngine.previewTimeout, valid: { true }), .destination(f.display.frame))
        XCTAssertEqual(f.run(.enterFullScreen), .success)
        XCTAssertTrue(f.fullScreen)
        XCTAssertEqual(f.writes, writes) // No size/position writes to a fullscreen window.
        XCTAssertEqual(f.run(.enterFullScreen), .success)
        XCTAssertEqual(f.fullScreenWrites, 1)
        XCTAssertEqual(f.run(.leftHalf), .unsupported)
        XCTAssertEqual(f.engine.preview(.command(.exitFullScreen), target: f.target, displays: [f.display], deadline: f.engine.clock() + NativeWindowEngine.previewTimeout, valid: { true }), .exitFullScreen)
        XCTAssertEqual(f.run(.exitFullScreen), .success)
        XCTAssertEqual(f.frames[f.target.fixtureID], desktop)
        XCTAssertEqual(f.run(.exitFullScreen), .success)
        XCTAssertEqual(f.fullScreenWrites, 2)
        XCTAssertEqual(f.run(.enterFullScreen), .success)
        XCTAssertEqual(f.engine.preview(.command(.restore), target: f.target, displays: [f.display], deadline: f.engine.clock() + NativeWindowEngine.previewTimeout, valid: { true }), .destination(f.original))
        XCTAssertEqual(f.run(.restore), .success)
        XCTAssertFalse(f.fullScreen)
        XCTAssertEqual(f.frames[f.target.fixtureID], f.original)
        XCTAssertTrue(f.engine.history.isEmpty)
    }

    func testRestoreSharesOneDeadlineAcrossFullscreenAndGeometryPhases() {
        let f = Fixture()
        XCTAssertEqual(f.run(.enterFullScreen), .success)
        f.afterWrite = { f.now += 0.2 }
        let deadline = f.now + 0.9
        XCTAssertEqual(f.engine.execute(.command(.restore), target: f.target, displays: [f.display], deadline: deadline, valid: { true }), .expired)
        XCTAssertFalse(f.fullScreen)
        XCTAssertEqual(f.writes, 1) // Exit consumed the budget; no refreshed geometry deadline.
        XCTAssertTrue(f.engine.history.isEmpty)
    }

    func testExecutorSuppliedExpiredDeadlinePreventsAnyWrite() {
        let f = Fixture()
        XCTAssertEqual(f.engine.execute(.command(.enterFullScreen), target: f.target, displays: [f.display], deadline: f.now, valid: { true }), .expired)
        XCTAssertEqual(f.fullScreenWrites, 0)
        XCTAssertEqual(f.writes, 0)
    }

    func testExitingAnExternallyEnteredFullScreenDoesNotInventRestoreHistory() {
        let f = Fixture()
        f.fullScreen = true; f.frames[f.target.fixtureID] = f.display.frame
        XCTAssertEqual(f.run(.restore), .noHistory)
        XCTAssertEqual(f.fullScreenWrites, 0)
        XCTAssertEqual(f.run(.exitFullScreen), .success)
        XCTAssertFalse(f.fullScreen)
        XCTAssertTrue(f.engine.history.isEmpty)
        XCTAssertEqual(f.run(.restore), .noHistory)
    }

    func testTransitionWaitsForObservedStateAndRejectsTimeoutUnsupportedAndFocusLoss() {
        let delayed = Fixture()
        delayed.access.setFullScreen = { _, enabled in delayed.fullScreenWrites += 1; return true }
        delayed.onWait = {
            if delayed.now >= 0.25 { delayed.fullScreen = true; delayed.frames[delayed.target.fixtureID] = delayed.display.frame }
        }
        XCTAssertEqual(delayed.run(.enterFullScreen), .success)
        XCTAssertGreaterThanOrEqual(delayed.now, 1)
        XCTAssertEqual(delayed.fullScreenWrites, 1)
        let stalled = Fixture()
        stalled.access.setFullScreen = { _, _ in true }
        XCTAssertEqual(stalled.run(.enterFullScreen), .expired)
        XCTAssertTrue(stalled.engine.history.isEmpty)
        XCTAssertEqual(stalled.writes, 0)
        let unsupported = Fixture(); unsupported.fullScreenSupported = false
        XCTAssertEqual(unsupported.run(.enterFullScreen), .unsupported)
        XCTAssertEqual(unsupported.fullScreenWrites, 0)
        let changed = Fixture(); changed.onWait = { changed.focused = .init(pid: 42, launchDate: changed.target.launchDate, element: nil) }
        XCTAssertEqual(changed.run(.enterFullScreen), .targetChanged)
        XCTAssertTrue(changed.engine.history.isEmpty)
        XCTAssertEqual(changed.writes, 0)
    }

    func testTransientFocusReadsDuringFullscreenExitRevalidateWithoutRepeatingWrites() {
        let f = Fixture()
        XCTAssertEqual(f.run(.enterFullScreen), .success)
        let start = f.now
        f.onWait = { f.focused = f.now < start + 0.25 ? nil : f.target }
        XCTAssertEqual(f.run(.exitFullScreen), .success)
        XCTAssertFalse(f.fullScreen)
        XCTAssertEqual(f.fullScreenWrites, 2)
        XCTAssertEqual(f.writes, 0)
    }

    func testUnknownFocusExpiresWithoutClaimingTargetChangedOrReplayingPlacement() {
        let f = Fixture()
        f.afterWrite = { f.focused = nil }
        XCTAssertEqual(f.run(.leftHalf), .expired)
        XCTAssertEqual(f.writes, 1)
        XCTAssertTrue(f.engine.history.isEmpty)
    }

    func testForegroundFallbackRequiresMissingAXValueAndValidWorkspacePID() {
        XCTAssertEqual(NativeWindowAccess.foregroundFallback(after: .noValue, workspacePID: 42), 42)
        XCTAssertNil(NativeWindowAccess.foregroundFallback(after: .noValue, workspacePID: nil))
        XCTAssertNil(NativeWindowAccess.foregroundFallback(after: .noValue, workspacePID: -1))
        let otherStatuses: [AXError] = [.cannotComplete, .apiDisabled, .attributeUnsupported, .success]
        for status in otherStatuses {
            XCTAssertNil(NativeWindowAccess.foregroundFallback(after: status, workspacePID: 42))
        }
    }

    func testWorkspaceFallbackStillRejectsAppAndWindowChanges() {
        let f = Fixture()
        var workspacePID = f.target.pid
        f.access.foregroundPID = { NativeWindowAccess.foregroundFallback(after: .noValue, workspacePID: workspacePID) }
        XCTAssertEqual(f.engine.capture(pid: f.target.pid), f.target)

        workspacePID = 43
        XCTAssertNil(f.engine.capture(pid: f.target.pid))
        XCTAssertEqual(f.run(.leftHalf), .targetChanged)

        workspacePID = f.target.pid
        f.focused = .init(pid: workspacePID, launchDate: f.target.launchDate, element: nil)
        XCTAssertEqual(f.run(.leftHalf), .targetChanged)
        XCTAssertEqual(f.writes, 0)
    }

    func testTransientForegroundReadBetweenPlacementWritesWaitsAndKeepsCapturedTarget() {
        let f = Fixture()
        var missed = false
        f.access.foregroundPID = {
            if f.writes == 1 && !missed { missed = true; return nil }
            return f.target.pid
        }
        XCTAssertEqual(f.run(.rightHalf), .success)
        XCTAssertTrue(missed)
        XCTAssertEqual(f.writes, 3)
        XCTAssertEqual(f.engine.history.first?.target, f.target)
    }

    func testReadRecoveryRejectsAnotherForegroundApplicationWithoutWriting() {
        let f = Fixture()
        var reads = 0
        f.access.foregroundPID = { reads += 1; return reads == 1 ? nil : 43 }
        XCTAssertEqual(f.run(.leftHalf), .targetChanged)
        XCTAssertEqual(f.writes, 0)
        XCTAssertEqual(reads, 2)
        XCTAssertLessThan(f.now, NativeWindowEngine.executionTimeout(.command(.leftHalf)))
    }

    func testKnownTargetChangeIsNotReconsideredAfterFocusReturns() {
        let f = Fixture()
        var changed = false
        let other = NativeWindowTarget(pid: f.target.pid, launchDate: f.target.launchDate, element: nil)
        f.access.focused = { _ in
            if f.writes == 1 && !changed { changed = true; return other }
            return f.target
        }
        XCTAssertEqual(f.run(.leftHalf), .targetChanged)
        XCTAssertEqual(f.writes, 1)
        XCTAssertTrue(f.engine.history.isEmpty)
    }

    func testPermitLossDuringUnavailableFocusReadStopsWithoutAnotherWrite() {
        let f = Fixture()
        var permitted = true
        f.afterWrite = { f.focused = nil }
        f.onWait = { permitted = false }
        XCTAssertEqual(f.run(.leftHalf, valid: { permitted }), .targetChanged)
        XCTAssertEqual(f.writes, 1)
        XCTAssertTrue(f.engine.history.isEmpty)
    }

    func testRestoreNeverExitsAnUnownedOrDisconnectedFullscreenWindow() {
        let f = Fixture()
        f.frames[f.target.fixtureID] = CGRect(x: 3000, y: 100, width: 600, height: 500)
        XCTAssertEqual(f.run(.enterFullScreen), .success)
        XCTAssertEqual(f.run(.restore), .unavailable)
        XCTAssertEqual(f.fullScreenWrites, 1)
    }

    func testRestorePreviewUsesOriginalBaselineAndNeverConsumesHistory() {
        let f = Fixture()
        XCTAssertEqual(f.engine.preview(.command(.restore), target: f.target, displays: [f.display], deadline: f.engine.clock() + NativeWindowEngine.previewTimeout, valid: { true }), .noHistory)
        XCTAssertEqual(f.run(.leftHalf), .success)
        XCTAssertEqual(f.run(.rightThird), .success)
        let writes = f.writes
        for _ in 0..<3 {
            XCTAssertEqual(f.engine.preview(.command(.restore), target: f.target, displays: [f.display], deadline: f.engine.clock() + NativeWindowEngine.previewTimeout, valid: { true }), .destination(f.original))
        }
        XCTAssertEqual(f.writes, writes)
        XCTAssertEqual(f.engine.history.count, 1)
        XCTAssertEqual(f.run(.restore), .success)
        XCTAssertTrue(f.engine.history.isEmpty)
        XCTAssertEqual(f.engine.preview(.command(.restore), target: f.target, displays: [f.display], deadline: f.engine.clock() + NativeWindowEngine.previewTimeout, valid: { true }), .noHistory)
    }
    func testExpiredRestoreHistoryIsNotPreviewedOrRevived() {
        let f = Fixture()
        XCTAssertEqual(f.run(.leftHalf), .success)
        f.now = 600
        XCTAssertEqual(f.engine.preview(.command(.restore), target: f.target, displays: [f.display], deadline: f.engine.clock() + NativeWindowEngine.previewTimeout, valid: { true }), .noHistory)
        XCTAssertEqual(f.engine.history.count, 1) // The read does not mutate history.
        XCTAssertEqual(f.run(.restore), .noHistory)
        XCTAssertTrue(f.engine.history.isEmpty)
    }

    func testPreviewRejectsExternalMovesFocusChangesAndUnavailableTargets() {
        let f = Fixture()
        XCTAssertEqual(f.run(.leftHalf), .success)
        f.frames[f.target.fixtureID] = f.original
        XCTAssertEqual(f.engine.preview(.command(.restore), target: f.target, displays: [f.display], deadline: f.engine.clock() + NativeWindowEngine.previewTimeout, valid: { true }), .noHistory)
        f.permission = false
        XCTAssertEqual(f.engine.preview(.command(.leftHalf), target: f.target, displays: [f.display], deadline: f.engine.clock() + NativeWindowEngine.previewTimeout, valid: { true }), .unavailable)
        f.permission = true; f.writable = false
        XCTAssertEqual(f.engine.preview(.command(.leftHalf), target: f.target, displays: [f.display], deadline: f.engine.clock() + NativeWindowEngine.previewTimeout, valid: { true }), .unavailable)
        f.writable = true; f.focused = nil
        XCTAssertEqual(f.engine.preview(.command(.leftHalf), target: f.target, displays: [f.display], deadline: f.engine.clock() + NativeWindowEngine.previewTimeout, valid: { true }), .expired)
        f.focused = f.target
        XCTAssertEqual(f.engine.preview(.command(.leftHalf), target: f.target, displays: [f.display], deadline: f.engine.clock() + NativeWindowEngine.previewTimeout, valid: { false }), .unavailable)
        XCTAssertEqual(f.writes, 3)
    }

    func testLayoutsPreserveBaselineAndRestoreConsumesHistory() {
        let f = Fixture()
        XCTAssertEqual(f.run(.leftHalf), .success)
        XCTAssertEqual(f.run(.rightThird), .success)
        XCTAssertEqual(f.run(.fillScreen), .success)
        XCTAssertEqual(f.run(.fillScreen), .success)
        XCTAssertEqual(f.frames[f.target.fixtureID], f.display.visibleFrame)
        XCTAssertEqual(f.run(.restore), .success)
        XCTAssertEqual(f.frames[f.target.fixtureID], f.original)
        XCTAssertTrue(f.engine.history.isEmpty)
        let writes = f.writes
        XCTAssertEqual(f.run(.restore), .noHistory)
        XCTAssertEqual(f.writes, writes)
    }
    func testManualMoveInvalidatesRestoreAndNextLayoutCapturesNewBaseline() {
        let f = Fixture()
        XCTAssertEqual(f.run(.leftHalf), .success)
        let manual = CGRect(x: 300, y: 300, width: 500, height: 400)
        f.frames[f.target.fixtureID] = manual
        let writes = f.writes
        XCTAssertEqual(f.run(.restore), .noHistory)
        XCTAssertEqual(f.writes, writes)
        XCTAssertEqual(f.run(.rightHalf), .success)
        XCTAssertEqual(f.run(.restore), .success)
        XCTAssertEqual(f.frames[f.target.fixtureID], manual)
    }
    func testPermissionFocusUnsupportedAndDeadlinePreventLateWrites() {
        let f = Fixture()
        f.permission = false
        XCTAssertEqual(f.run(.leftHalf), .unavailable)
        f.permission = true; f.writable = false
        XCTAssertEqual(f.run(.leftHalf), .unsupported)
        XCTAssertEqual(f.writes, 0)
        f.writable = true
        f.focused = .init(pid: 42, launchDate: f.target.launchDate, element: nil)
        XCTAssertEqual(f.run(.leftHalf), .targetChanged)
        f.focused = f.target
        XCTAssertEqual(f.run(.leftHalf, valid: { false }), .targetChanged)
        XCTAssertEqual(f.writes, 0)
        f.afterWrite = { f.now = 1 }
        XCTAssertEqual(f.run(.leftHalf), .expired)
        XCTAssertEqual(f.writes, 1)
        XCTAssertTrue(f.engine.history.isEmpty)
    }
    func testFocusOrPermissionLossMidWriteDoesNotRedirectOrOwnPartialWork() {
        for losePermission in [true, false] {
            let f = Fixture()
            f.afterWrite = {
                if losePermission { f.permission = false }
                else { f.focused = .init(pid: 42, launchDate: f.target.launchDate, element: nil) }
            }
            XCTAssertEqual(f.run(.rightHalf), losePermission ? .unavailable : .targetChanged)
            XCTAssertEqual(f.writes, 1)
            XCTAssertTrue(f.engine.history.isEmpty)
        }
    }
    func testConstrainedAndPartialPlacementKeepHonestResultAndRestoreBaseline() {
        let f = Fixture(); f.minimumWidth = 600
        XCTAssertEqual(f.run(.rightThird), .constrained)
        XCTAssertEqual(f.frames[f.target.fixtureID]?.maxX, f.display.visibleFrame.maxX)
        XCTAssertEqual(f.run(.restore), .success)
        XCTAssertEqual(f.frames[f.target.fixtureID], f.original)
        let partial = Fixture(); partial.failWriteAt = 2
        XCTAssertEqual(partial.run(.rightThird), .failed)
        partial.failWriteAt = nil
        XCTAssertEqual(partial.run(.restore), .success)
        XCTAssertEqual(partial.frames[partial.target.fixtureID], partial.original)
    }
    func testWindowLifetimeEvictionAndNoHistoryAfterRestart() {
        let f = Fixture()
        for _ in 0..<3 {
            f.target = .init(pid: 42, launchDate: Date(timeIntervalSince1970: 100), element: nil)
            f.focused = f.target; f.frames[f.target.fixtureID] = f.original
            XCTAssertEqual(f.run(.leftHalf), .success)
        }
        XCTAssertEqual(f.engine.history.count, 2)
        f.frames.removeValue(forKey: f.engine.history[0].target.fixtureID)
        f.engine.purgeClosed()
        XCTAssertEqual(f.engine.history.count, 1)
        let restart = NativeWindowEngine(access: f.access, clock: { f.now })
        XCTAssertEqual(restart.execute(.command(.restore), target: f.target, displays: [f.display], deadline: f.now + NativeWindowEngine.executionTimeout(.command(.restore)), valid: { true }), .noHistory)
        f.engine.purge(pid: 42)
        XCTAssertTrue(f.engine.history.isEmpty)
        f.target = .init(pid: 42, launchDate: Date(timeIntervalSince1970: 200), element: nil)
        f.focused = f.target; f.frames[f.target.fixtureID] = f.original
        XCTAssertEqual(f.run(.restore), .noHistory)
        XCTAssertEqual(f.run(.leftHalf), .success)
        f.now = 601; f.engine.purge()
        XCTAssertTrue(f.engine.history.isEmpty)
    }
    func testDisconnectedRestoreDestinationIsNotWritten() {
        let f = Fixture(); f.frames[f.target.fixtureID] = CGRect(x: 3000, y: 100, width: 600, height: 500)
        XCTAssertEqual(f.run(.leftHalf), .success)
        let writes = f.writes
        XCTAssertEqual(f.run(.restore), .unavailable)
        XCTAssertEqual(f.writes, writes)
    }
    func testRestorePreservesOriginalDisplaySpanningFrame() {
        let f = Fixture()
        let second = WindowGeometry.Display(id: 2, frame: CGRect(x: 1200, y: 0, width: 1200, height: 1000),
            visibleFrame: CGRect(x: 1200, y: 25, width: 1200, height: 925), scale: 1)
        let original = CGRect(x: 800, y: 100, width: 600, height: 500)
        f.frames[f.target.fixtureID] = original
        let screens = [f.display, second]
        XCTAssertEqual(f.engine.execute(.command(.leftHalf), target: f.target, displays: screens, deadline: f.engine.clock() + NativeWindowEngine.executionTimeout(.command(.leftHalf)), valid: { true }), .success)
        XCTAssertEqual(f.engine.execute(.command(.restore), target: f.target, displays: screens, deadline: f.engine.clock() + NativeWindowEngine.executionTimeout(.command(.restore)), valid: { true }), .success)
        XCTAssertEqual(f.frames[f.target.fixtureID], original)
    }
    func testValidityLostDuringFocusReadPreventsFirstWrite() {
        let f = Fixture(); var valid = true
        f.access.focused = { _ in valid = false; return f.target }
        XCTAssertEqual(f.engine.execute(.command(.leftHalf), target: f.target, displays: [f.display], deadline: 0.5, valid: { valid }), .targetChanged)
        XCTAssertEqual(f.writes, 0)
    }

    func testPreviewReadConsumesSuppliedDeadlineWithoutRenewal() {
        let f = Fixture()
        f.access.focused = { _ in f.now = 0.5; return f.target }
        XCTAssertEqual(f.engine.preview(.command(.leftHalf), target: f.target, displays: [f.display], deadline: 0.5, valid: { true }), .expired)
        XCTAssertEqual(f.writes, 0)
    }

}
