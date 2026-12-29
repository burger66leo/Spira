import AppKit
import SwiftUI

/// A passive, in-memory test window over the actual Settings window.
/// It hosts the production surface without input owners, preferences or Actions.
struct FeedbackNativePreview<Content: View>: NSViewRepresentable {
    @Environment(\.locale) private var locale
    let presented: Bool
    let plan: FeedbackPresentationPlan
    /// Optional top-left content coordinate for SwiftUI placement transforms.
    var anchorInContent: CGPoint? = nil
    var dialLifetime: FeedbackPreviewLifetime? = nil
    @ViewBuilder var content: () -> Content

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.onDetach = { [weak coordinator = context.coordinator] in coordinator?.detach() }
        view.onAttachOrLayout = { [weak view, weak coordinator = context.coordinator] in
            guard let view else { return }
            coordinator?.refresh(anchor: view)
        }
        return view
    }
    func updateNSView(_ view: AnchorView, context: Context) {
        let coordinator = context.coordinator
        guard presented, dialLifetime?.isActive != false else { coordinator.close(); return }
        coordinator.requested = true
        dialLifetime?.onDismiss = { [weak coordinator] in coordinator?.close() }
        coordinator.plan = plan
        coordinator.anchorInContent = anchorInContent
        coordinator.content = AnyView(content().environment(\.locale, locale))
        coordinator.refresh(anchor: view)
    }
    static func dismantleNSView(_ view: AnchorView, coordinator: Coordinator) { coordinator.close() }

    final class AnchorView: NSView {
        var onDetach: (() -> Void)?
        var onAttachOrLayout: (() -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { onDetach?() } else { onAttachOrLayout?() }
        }
        override func layout() {
            super.layout()
            onAttachOrLayout?()
        }
    }

    @MainActor final class Coordinator {
        var requested = false
        var plan: FeedbackPresentationPlan?
        var anchorInContent: CGPoint?
        var content: AnyView?
        private let host = FeedbackPanelHost()
        func refresh(anchor: NSView) {
            guard requested, let plan, let content, let window = anchor.window, !anchor.bounds.isEmpty else { return }
            let local: CGPoint
            if let anchorInContent, let contentView = window.contentView {
                // SwiftUI global geometry includes placement transforms that NSView.convert may miss.
                let point = CGPoint(x: anchorInContent.x,
                    y: contentView.isFlipped ? anchorInContent.y : contentView.bounds.height - anchorInContent.y)
                local = contentView.convert(point, to: nil)
            } else {
                local = anchor.convert(CGPoint(x: anchor.bounds.midX, y: anchor.bounds.midY), to: nil)
            }
            let point = window.convertPoint(toScreen: local)
            host.show(plan: plan, anchor: .contentCenter(point), visibleFrame: window.screen?.visibleFrame ?? window.frame,
                      parent: window, level: window.level, content: content)
        }
        // Initial attachment may pass through a nil window; keep the pending request.
        func detach() { host.hide() }
        func close() { requested = false; plan = nil; content = nil; host.hide() }
    }
}
