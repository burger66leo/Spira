import AppKit
import SwiftUI
import XCTest

/// Exercise the actual SwiftUI container, including retained identity and page activity.
final class SpiraPageStackTests: XCTestCase {

    @MainActor func testSwipeMonitorDetachesAndReleasesCallbacks() {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 400),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        weak var weakView: SpiraPageSwipeView?
        weak var weakOwner: NSObject?
        autoreleasepool {
            let view = SpiraPageSwipeView(frame: window.contentView!.bounds)
            let owner = NSObject()
            weakView = view; weakOwner = owner
            view.changed = { [owner] _ in _ = owner }
            window.contentView!.addSubview(view)
            XCTAssertTrue(view.isMonitoring)
            XCTAssertNil(view.hitTest(.zero))
            view.removeFromSuperview()
            XCTAssertFalse(view.isMonitoring)
            window.contentView!.addSubview(view)
            XCTAssertTrue(view.isMonitoring)
            view.stop()
            XCTAssertFalse(view.isMonitoring)
            XCTAssertNil(view.changed)
            view.removeFromSuperview()
        }
        XCTAssertNil(weakView)
        XCTAssertNil(weakOwner)
        window.close()
    }

    @MainActor func testSwipeRoutingCommitsOnceAndQuarantinesMomentumAcrossRouteChanges() {
        _ = NSApplication.shared
        let window = SwipeProbeWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 400),
                                      styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = SpiraPageSwipeView(frame: window.contentView!.bounds)
        window.contentView!.addSubview(view)
        defer { view.stop(); view.removeFromSuperview(); window.close() }
        view.enabled = true
        var completions: [Bool] = []
        view.finished = { completions.append($0) }
        func scroll(_ x: CGFloat, _ phase: NSEvent.Phase, momentum: NSEvent.Phase = [],
                    precise: Bool = true, location: NSPoint = NSPoint(x: 20, y: 20)) -> Bool {
            view.routeScroll(x: x, y: 0, phase: phase, momentum: momentum, precise: precise, location: location)
        }
        XCTAssertFalse(scroll(200, .changed)) // A gesture must start in this container.
        XCTAssertFalse(scroll(200, .began, precise: false))
        XCTAssertFalse(scroll(200, .began, location: NSPoint(x: -1, y: 20)))
        XCTAssertFalse(scroll(200, .changed))
        XCTAssertTrue(scroll(20, .began))
        XCTAssertTrue(scroll(120, .changed))
        XCTAssertTrue(scroll(0, .ended))
        XCTAssertEqual(completions, [true])
        XCTAssertFalse(scroll(0, .ended))
        view.reset() // External navigation/availability changes must not release claimed momentum.
        view.enabled = false
        XCTAssertTrue(scroll(300, [], momentum: .changed))
        XCTAssertTrue(scroll(0, [], momentum: .ended))
        XCTAssertEqual(completions, [true])
        XCTAssertFalse(scroll(200, .began))
        view.enabled = true
        XCTAssertTrue(scroll(140, .began))
        XCTAssertTrue(scroll(0, .cancelled))
        XCTAssertEqual(completions, [true, false])
        XCTAssertTrue(scroll(140, .began))
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        XCTAssertFalse(scroll(0, .ended))
        XCTAssertEqual(completions, [true, false])
        XCTAssertTrue(scroll(140, .began))
        NotificationCenter.default.post(name: NSWindow.didResizeNotification, object: window)
        XCTAssertFalse(scroll(0, .ended))
        XCTAssertEqual(completions, [true, false])
        window.close()
        XCTAssertFalse(view.isMonitoring)
    }

    @MainActor func testInteractiveReturnRetainsPathUntilCommitAndCancelsOnNavigation() async throws {
        _ = NSApplication.shared
        let state = StackProbeState()
        state.pages = [0, 1]; state.canGoBack = true
        let host = NSHostingView(rootView: StackProbe(state: state))
        let window = SwipeProbeWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 500),
                                      styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        func render() async throws {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(250))
            host.layoutSubtreeIfNeeded()
        }
        func findSwipeView(_ parent: NSView) -> SpiraPageSwipeView? {
            if let view = parent as? SpiraPageSwipeView { return view }
            return parent.subviews.lazy.compactMap { findSwipeView($0) }.first
        }
        try await render()
        let view = try XCTUnwrap(findSwipeView(host))
        let rootIdentity = state.identities[0]
        let originalFrame = try XCTUnwrap(state.frames[1])
        func scroll(_ fraction: CGFloat, _ phase: NSEvent.Phase) {
            _ = view.routeScroll(x: view.bounds.width * fraction, y: 0, phase: phase,
                                 location: NSPoint(x: view.bounds.midX, y: view.bounds.midY))
        }
        scroll(0.15, .began)
        try await render()
        XCTAssertGreaterThan(try XCTUnwrap(state.frames[1]).minX, originalFrame.minX)
        XCTAssertEqual(state.pages, [0, 1])
        scroll(0, .ended)
        try await render()
        XCTAssertEqual(state.pages, [0, 1])
        XCTAssertEqual(state.popCount, 0)
        scroll(0.4, .began)
        state.pages = [0, 2]
        try await render()
        scroll(0, .ended)
        try await render()
        XCTAssertEqual(state.pages, [0, 2])
        XCTAssertEqual(state.popCount, 0)
        scroll(0.4, .began)
        state.canGoBack = false
        try await render()
        scroll(0, .ended)
        try await render()
        XCTAssertEqual(state.pages, [0, 2])
        state.canGoBack = true
        try await render()
        scroll(0.4, .began)
        scroll(0, .ended)
        try await render()
        XCTAssertEqual(state.pages, [0])
        XCTAssertEqual(state.popCount, 1)
        XCTAssertEqual(state.identities[0], rootIdentity)
    }

    @MainActor func testAttachedSheetBlocksAdmissionAndCancelsAnExistingSwipe() async throws {
        _ = NSApplication.shared
        let window = SwipeProbeWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 400),
                                      styleMask: [.titled], backing: .buffered, defer: false)
        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 160),
                             styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; sheet.isReleasedWhenClosed = false
        let view = SpiraPageSwipeView(frame: window.contentView!.bounds)
        window.contentView!.addSubview(view)
        defer {
            if window.attachedSheet != nil { window.endSheet(sheet) }
            view.stop(); view.removeFromSuperview()
            sheet.orderOut(nil); sheet.close(); window.close()
        }
        view.enabled = true
        var completions: [Bool] = []
        var cancellations = 0
        view.finished = { completions.append($0) }
        view.cancelled = { cancellations += 1 }
        func scroll(_ x: CGFloat, _ phase: NSEvent.Phase) -> Bool {
            view.routeScroll(x: x, y: 0, phase: phase, location: NSPoint(x: 20, y: 20))
        }
        window.beginSheet(sheet, completionHandler: { _ in })
        XCTAssertTrue(window.attachedSheet === sheet)
        XCTAssertTrue(window.isKeyWindow) // Isolate sheet admission from the separate key-window guard.
        XCTAssertFalse(scroll(160, .began))
        XCTAssertFalse(scroll(0, .ended))
        XCTAssertTrue(completions.isEmpty)
        window.endSheet(sheet); sheet.orderOut(nil)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertNil(window.attachedSheet)
        XCTAssertTrue(scroll(160, .began))
        let cancellationsBeforeSheet = cancellations
        window.beginSheet(sheet, completionHandler: { _ in })
        XCTAssertTrue(window.attachedSheet === sheet)
        XCTAssertFalse(scroll(0, .changed))
        XCTAssertGreaterThan(cancellations, cancellationsBeforeSheet)
        window.endSheet(sheet); sheet.orderOut(nil)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertNil(window.attachedSheet)
        XCTAssertFalse(scroll(0, .ended)) // Dismissing the sheet cannot complete the abandoned swipe.
        XCTAssertTrue(completions.isEmpty)
        XCTAssertTrue(scroll(160, .began))
        XCTAssertTrue(scroll(0, .ended))
        XCTAssertEqual(completions, [true])
    }

    @MainActor func testReduceMotionKeepsPageStationaryAndSupportsCancelAndReturn() async throws {
        _ = NSApplication.shared
        let state = StackProbeState()
        state.pages = [0, 1]; state.canGoBack = true
        let host = NSHostingView(rootView: StackProbe(state: state, reduceMotion: true, disablesAnimations: false))
        let window = SwipeProbeWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 500),
                                      styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        func render() async throws {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(250))
            host.layoutSubtreeIfNeeded()
        }
        func findSwipeView(_ parent: NSView) -> SpiraPageSwipeView? {
            if let view = parent as? SpiraPageSwipeView { return view }
            return parent.subviews.lazy.compactMap { findSwipeView($0) }.first
        }
        try await render()
        let view = try XCTUnwrap(findSwipeView(host))
        let originalFrame = try XCTUnwrap(state.frames[1])
        let rootIdentity = state.identities[0]
        XCTAssertGreaterThan(originalFrame.width, 0)
        func scroll(_ fraction: CGFloat, _ phase: NSEvent.Phase) {
            _ = view.routeScroll(x: view.bounds.width * fraction, y: 0, phase: phase,
                                 location: NSPoint(x: view.bounds.midX, y: view.bounds.midY))
        }
        scroll(0.4, .began)
        try await render()
        XCTAssertEqual(state.frames[1], originalFrame)
        XCTAssertEqual(state.pages, [0, 1])
        XCTAssertEqual(state.popCount, 0)
        scroll(0, .cancelled)
        try await render()
        XCTAssertEqual(state.frames[1], originalFrame)
        XCTAssertEqual(state.pages, [0, 1])
        XCTAssertEqual(state.popCount, 0)
        scroll(0.4, .began)
        try await render()
        XCTAssertEqual(state.frames[1], originalFrame)
        scroll(0, .ended)
        try await render()
        XCTAssertEqual(state.pages, [0])
        XCTAssertEqual(state.popCount, 1)
        XCTAssertEqual(state.identities[0], rootIdentity)
        XCTAssertNil(state.identities[1])
    }

    @MainActor func testPushPopRetainsCoveredPagesAndReleasesRemovedPages() async throws {
        _ = NSApplication.shared
        let state = StackProbeState()
        let host = NSHostingView(rootView: StackProbe(state: state))
        host.frame = NSRect(x: 0, y: 0, width: 560, height: 620)
        func render() async throws {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(100))
            host.layoutSubtreeIfNeeded()
        }
        try await render()
        let rootIdentity = try XCTUnwrap(state.identities[0])
        state.pages = [0, 1]
        try await render()
        let childIdentity = try XCTUnwrap(state.identities[1])
        XCTAssertEqual(state.identities[0], rootIdentity)
        XCTAssertEqual(state.active, [0: false, 1: true])
        state.pages = [0, 1, 2]
        try await render()
        XCTAssertEqual(state.identities[1], childIdentity)
        XCTAssertEqual(state.active, [0: false, 1: false, 2: true])
        state.pages = [0, 1]
        try await render()
        XCTAssertEqual(state.identities[1], childIdentity)
        XCTAssertEqual(state.active, [0: false, 1: true])
        XCTAssertNil(state.identities[2])
        // A different route at the same depth must get a fresh local state identity.
        state.pages = [0, 3]
        try await render()
        XCTAssertNil(state.identities[1])
        XCTAssertNotEqual(state.identities[3], childIdentity)
        // Returning to root removes every deeper page, including interrupted paths.
        state.pages = [0]
        try await render()
        XCTAssertEqual(state.identities, [0: rootIdentity])
        XCTAssertEqual(state.active, [0: true])
    }
}

@MainActor private final class StackProbeState: ObservableObject {
    @Published var pages = [0]
    @Published var canGoBack = false
    var popCount = 0
    var identities: [Int: UUID] = [:]
    var active: [Int: Bool] = [:]
    var frames: [Int: CGRect] = [:]
}
private struct StackProbe: View {
    @ObservedObject var state: StackProbeState
    var reduceMotion = false
    var disablesAnimations = true
    var body: some View {
        SpiraPageStack(pages: state.pages, canGoBack: state.canGoBack, onBack: {
            guard state.canGoBack, state.pages.count > 1 else { return }
            state.pages.removeLast(); state.popCount += 1
        }, reduceMotionOverride: reduceMotion) { page in StackProbePage(page: page, state: state) }
            .transaction { $0.disablesAnimations = disablesAnimations }
    }
}
private struct StackProbePage: View {
    let page: Int
    let state: StackProbeState
    @State private var identity = UUID()
    @Environment(\.spiraPageIsActive) private var active
    var body: some View {
        Color.clear
            .onAppear { state.identities[page] = identity }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { state.frames[page] = $0 }
            .onChange(of: active, initial: true) { _, value in state.active[page] = value }
            .onDisappear { state.identities.removeValue(forKey: page); state.active.removeValue(forKey: page) }
    }
}

/// No visible/key window is needed for deterministic event admission tests.
@MainActor private final class SwipeProbeWindow: NSWindow {
    override var isKeyWindow: Bool { true }
}
