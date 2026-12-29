import AppKit
import SwiftUI

/// Shared passive-window lifecycle. Controllers provide state; the host only places and renders a plan.
@MainActor final class FeedbackPanelHost {
    private var panel: GestureOverlayPanel?
    private var host: NSHostingView<AnyView>?
    private var closeObserver: NSObjectProtocol?
    private var contentIdentity: AnyHashable?
    private var renderedPlan: FeedbackPresentationPlan?
    private var renderedClip: CGRect?
    var isVisible: Bool { panel?.isVisible == true }

    func show(plan: FeedbackPresentationPlan, anchor: FeedbackWindowPlacement.Anchor, visibleFrame: CGRect,
              parent: NSWindow? = nil, level: NSWindow.Level = .statusBar, animate: Bool = false, contentIdentity: AnyHashable? = nil, content: @autoclosure () -> AnyView) {
        let placement = FeedbackWindowPlacement.resolve(plan: plan, anchor: anchor, visibleFrame: visibleFrame)
        guard !placement.frame.isNull, !placement.frame.isEmpty else { hide(); return }
        let clip = placement.canvasClip
        let replaceContent = host == nil || contentIdentity == nil || self.contentIdentity != contentIdentity
            || renderedPlan != plan || renderedClip != clip
        let root: AnyView? = replaceContent ? AnyView(content().frame(width: plan.canvas.canvasSize.width, height: plan.canvas.canvasSize.height)
            .offset(x: -clip.minX, y: -clip.minY)
            .frame(width: clip.width, height: clip.height, alignment: .topLeading).clipped()) : nil
        if panel == nil {
            let panel = GestureOverlayPanel(frame: placement.frame)
            panel.level = level
            let host = NSHostingView(rootView: root!)
            panel.contentView = host
            if let parent {
                parent.addChildWindow(panel, ordered: .above)
                closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification,
                    object: parent, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.hide() } }
            }
            self.panel = panel; self.host = host
        } else if let root { host?.rootView = root }
        self.contentIdentity = contentIdentity; renderedPlan = plan; renderedClip = clip
        let resizing = panel?.frame.size != placement.frame.size
        if panel?.frame != placement.frame {
            panel?.setFrame(placement.frame, display: true, animate: animate && isVisible && resizing)
        }
        if !isVisible { panel?.orderFrontRegardless() }
    }
    func hide() {
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver); self.closeObserver = nil }
        if let panel { panel.parent?.removeChildWindow(panel) }
        panel?.orderOut(nil)
        panel = nil; host = nil
        contentIdentity = nil; renderedPlan = nil; renderedClip = nil
    }
}

/// Navigation closes the native panel before SwiftUI lays out or dismantles its anchor.
@MainActor final class FeedbackPreviewLifetime {
    private(set) var isActive = false
    var onDismiss: (() -> Void)?

    func setActive(_ active: Bool) {
        isActive = active
        if !active {
            onDismiss?()
            onDismiss = nil
        }
    }
}
