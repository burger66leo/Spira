import AppKit
import SwiftUI

/// Passive target footprint adapted from Rectangle v2.0.3 FootprintWindow.
/// It never activates, takes input or touches the target window.
@MainActor final class NativeWindowDestinationController {
    private var panel: NativeWindowDestinationPanel?
    private var timer: Timer?
    private var motion: WindowDestinationMotion?
    private var destination: CGRect?
    private var displayID: UInt32?
    private let clock: () -> TimeInterval

    init(clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) { self.clock = clock }
    var isAnimating: Bool { motion != nil }
    #if DEBUG
    var debugPanel: NSPanel? { panel }
    var debugHasTimer: Bool { timer?.isValid == true }
    #endif

    func show(axFrame: CGRect) {
        guard let primary = NSScreen.screens.first, WindowGeometry.valid(axFrame) else { hide(); return }
        let frame = WindowGeometry.axFrame(axFrame, primaryTop: primary.frame.maxY)
        let screen = NSScreen.screens.max { left, right in
            func area(_ screen: NSScreen) -> CGFloat {
                let overlap = screen.frame.intersection(frame)
                return overlap.isNull ? 0 : overlap.width * overlap.height
            }
            return area(left) < area(right)
        }
        show(frame: frame, displayID: screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32,
             reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    /// Only the native passive panel moves; the target application's AX frame never animates.
    func show(frame: CGRect, displayID nextDisplay: UInt32?, reduceMotion: Bool) {
        guard WindowGeometry.valid(frame) else { hide(); return }
        let panel = self.panel ?? NativeWindowDestinationPanel()
        self.panel = panel
        let visible = panel.isVisible
        let sameDisplay = displayID != nil && displayID == nextDisplay
        displayID = nextDisplay
        if destination == frame, visible {
            if (reduceMotion || !sameDisplay), isAnimating { stopAnimation(); panel.setFrame(frame, display: true) }
            return
        }
        destination = frame
        if visible, sameDisplay, !reduceMotion, panel.frame != frame {
            // Retarget from the last drawn frame. One timer serves the latest destination;
            // intermediate requests never enqueue another animation or retain another panel.
            motion = .init(from: panel.frame, to: frame, startedAt: clock())
            if timer == nil {
                let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.tick() }
                }
                self.timer = timer
                RunLoop.main.add(timer, forMode: .common)
            }
        } else {
            stopAnimation()
            panel.setFrame(frame, display: true)
        }
        if !visible { panel.orderFrontRegardless() }
    }
    private func tick() {
        guard let panel, let motion else { stopAnimation(); return }
        let now = clock()
        panel.setFrame(motion.frame(at: now), display: true)
        if motion.progress(at: now) >= 1 { stopAnimation() }
    }
    private func stopAnimation() {
        timer?.invalidate(); timer = nil; motion = nil
    }
    func hide() {
        stopAnimation()
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel?.close()
        panel = nil; destination = nil; displayID = nil
    }
    deinit { timer?.invalidate() }
}

private final class NativeWindowDestinationPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false
        ignoresMouseEvents = true; isReleasedWhenClosed = false
        hidesOnDeactivate = false; animationBehavior = .none
        level = .modalPanel; collectionBehavior = [.transient, .ignoresCycle]
        contentView = NSHostingView(rootView: WindowDestinationOutline())
    }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
