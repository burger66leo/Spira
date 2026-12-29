import AppKit
import SwiftUI

/// Covered pages remain mounted, but only the top page receives input, focus or AX.
private struct SpiraPageActiveKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    var spiraPageIsActive: Bool {
        get { self[SpiraPageActiveKey.self] } set { self[SpiraPageActiveKey.self] = newValue }
    }
}

/// A presentation-only stack. The feature owns its typed path and all mutations.
/// Stable depths retain covered pages' local state and scroll positions.
struct SpiraPageStack<Page: Hashable, Content: View>: View {
    let pages: [Page]
    var canGoBack = false
    var onBack: (() -> Void)? = nil
    // Canvas and presentation tests can select motion without changing system preferences.
    var reduceMotionOverride: Bool? = nil
    @ViewBuilder let content: (Page) -> Content
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }
    @Environment(\.settingsSurfaceHierarchy) private var surface
    @Environment(\.spiraPageIsActive) private var parentIsActive
    @Environment(\.isEnabled) private var isEnabled
    @State private var swipeProgress: CGFloat = 0
    @State private var settling = false
    @State private var swipeVisit = UUID()
    private var swipeEnabled: Bool { parentIsActive && isEnabled && canGoBack && pages.count > 1 && onBack != nil }
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                ForEach(Array(pages.enumerated()), id: \.offset) { depth, page in
                    let active = parentIsActive && depth == pages.count - 1
                    content(page)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(surface.background)
                        .environment(\.spiraPageIsActive, active)
                        .disabled(!active || swipeProgress > 0 || settling)
                        .allowsHitTesting(active && swipeProgress == 0 && !settling)
                        .accessibilityHidden(!active)
                        .offset(x: depth == pages.count - 1 && !reduceMotion ? geometry.size.width * swipeProgress : 0)
                        .opacity(depth == pages.count - 1 && reduceMotion ? 1 - swipeProgress : 1)
                        .id(page)
                        .zIndex(Double(depth))
                        .transition(reduceMotion ? .opacity : .move(edge: .trailing))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
            .background {
                if onBack != nil {
                    SpiraPageSwipeBridge(enabled: swipeEnabled && !settling, identity: AnyHashable(pages),
                        changed: { progress in swipeProgress = progress }, finished: { commit in
                            settleSwipe(commit: commit)
                        }, cancelled: cancelSwipe)
                }
            }
        }
        .onChange(of: pages) { _, _ in cancelSwipe() }
        .onChange(of: swipeEnabled) { _, enabled in if !enabled { cancelSwipe() } }
        .onDisappear { cancelSwipe() }
        .animation(reduceMotion ? .easeInOut(duration: 0.12) : .smooth(duration: 0.30, extraBounce: 0), value: pages)
    }
    private func cancelSwipe() {
        guard swipeProgress != 0 || settling else { return }
        swipeVisit = UUID()
        var transaction = Transaction(); transaction.disablesAnimations = true
        withTransaction(transaction) { swipeProgress = 0; settling = false }
    }
    private func settleSwipe(commit: Bool) {
        guard !settling else { return }
        settling = true
        let visit = swipeVisit
        withAnimation(.easeOut(duration: reduceMotion ? 0.12 : 0.18)) {
            swipeProgress = commit ? 1 : 0
        } completion: {
            guard visit == swipeVisit else { return }
            let shouldReturn = commit && swipeEnabled
            var transaction = Transaction(); transaction.disablesAnimations = true
            withTransaction(transaction) {
                swipeProgress = 0; settling = false
                if shouldReturn { onBack?() }
            }
        }
    }
}

/// The transparent view scopes a local monitor to its window and bounds, without intercepting clicks.
private struct SpiraPageSwipeBridge: NSViewRepresentable {
    let enabled: Bool
    let identity: AnyHashable
    let changed: (CGFloat) -> Void
    let finished: (Bool) -> Void
    let cancelled: () -> Void
    func makeNSView(context: Context) -> SpiraPageSwipeView { SpiraPageSwipeView() }
    func updateNSView(_ view: SpiraPageSwipeView, context: Context) {
        if view.identity != identity || view.enabled != enabled { view.reset() }
        view.identity = identity; view.enabled = enabled
        view.changed = changed; view.finished = finished; view.cancelled = cancelled
    }
    static func dismantleNSView(_ view: SpiraPageSwipeView, coordinator: ()) { view.stop() }
}

@MainActor final class SpiraPageSwipeView: NSView {
    var enabled = false
    var identity: AnyHashable?
    var changed: ((CGFloat) -> Void)?
    var finished: ((Bool) -> Void)?
    var cancelled: (() -> Void)?
    private var monitor: Any?
    private var observers: [NSObjectProtocol] = []
    private var sequence: SpiraPageSwipeSequence?
    private var consumesMomentum = false
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if monitor != nil { cancelled?() }
        removeMonitoring()
        guard let window else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            guard let self else { return event }
            return self.handle(event)
        }
        for name in [NSWindow.didResignKeyNotification, NSWindow.willCloseNotification, NSWindow.didResizeNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.cancel()
                    if name == NSWindow.willCloseNotification { self?.removeMonitoring() }
                }
            })
        }
    }
    var isMonitoring: Bool { monitor != nil }
    // Keep claimed momentum quarantined across route/permission changes until a fresh gesture.
    func reset() { sequence = nil }
    private func cancel() { reset(); cancelled?() }
    private func removeMonitoring() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
        reset(); consumesMomentum = false
    }
    func stop() {
        removeMonitoring()
        changed = nil; finished = nil; cancelled = nil
    }
    // Called only by the local monitor; synthetic tests exercise the same admission and routing.
    func handle(_ event: NSEvent) -> NSEvent? {
        guard let window, event.window === window else { return event }
        guard event.type == .scrollWheel else { cancel(); return event }
        return routeScroll(x: event.scrollingDeltaX, y: event.scrollingDeltaY,
            phase: event.phase, momentum: event.momentumPhase, precise: event.hasPreciseScrollingDeltas,
            location: convert(event.locationInWindow, from: nil)) ? nil : event
    }
    /// Normalized AppKit input keeps admission, cancellation and momentum routing testable.
    func routeScroll(x: CGFloat, y: CGFloat, phase: NSEvent.Phase, momentum: NSEvent.Phase = [],
                     precise: Bool = true, location: NSPoint) -> Bool {
        guard let window else { return false }
        if !momentum.isEmpty { return consumesMomentum }
        let begins = phase.contains(.began)
        if begins { reset(); consumesMomentum = false }
        guard enabled, window.isKeyWindow, window.attachedSheet == nil, !window.inLiveResize else {
            if sequence != nil { cancel() }
            return false
        }
        if begins {
            guard precise, bounds.contains(location) else { return false }
            sequence = SpiraPageSwipeSequence()
        }
        guard var current = sequence else { return false }
        let claimed = current.move(x: x, y: y, width: bounds.width)
        sequence = current
        if claimed { consumesMomentum = true; changed?(current.progress) }
        if phase.contains(.cancelled) || phase.contains(.ended) {
            sequence = nil
            if claimed { finished?(!phase.contains(.cancelled) && current.commits) }
        }
        return claimed
    }
}
