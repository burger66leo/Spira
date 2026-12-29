import AppKit
import SwiftUI

@MainActor final class CommandRingController {
    private let host = FeedbackPanelHost()
    private var backdrop = FeedbackBackdropStyle.dial
    private let model: CommandRingModel
    private let preferences: PreferenceStore
    init(model: CommandRingModel? = nil, preferences: PreferenceStore = PreferenceStore()) {
        self.model = model ?? CommandRingModel(); self.preferences = preferences
    }
    private var revealID = UUID()
    private var dismissID = UUID()
    var isShowing: Bool { host.isVisible }

    func show(_ presentation: RingPresentation, pointer: CGPoint) {
        dismissID = UUID()
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main {
            model.labelAbove = BubbleLayout.labelAbove(pointer: pointer, visibleFrame: screen.visibleFrame)
        }
        withTransaction(Transaction(animation: nil)) {
            model.appearance = preferences.enumValue(.ringAppearance, as: RingAppearance.self)
            backdrop.radius = preferences.number(.backgroundBlur)
            model.present(presentation)
        }
        let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        host.show(plan: model.plan(backdrop: backdrop), anchor: .interaction(pointer, keepForegroundVisible: false),
            visibleFrame: screen?.visibleFrame ?? .zero,
            content: AnyView(AppAppearanceScope(appearanceOverride: FloatingFeedbackStyle.colorScheme, preferences: preferences) { CommandRingView(model: model, backdrop: backdrop) }))
        let id = UUID()
        revealID = id
        DispatchQueue.main.asyncAfter(deadline: .now() + RingMotion.revealDelay) { [weak self] in
            guard let self, self.revealID == id else { return }
            withAnimation(.spring(response: RingMotion.springResponse, dampingFraction: RingMotion.springDamping)) {
                self.model.reveal = 1
            }
        }
    }

    func update(_ presentation: RingPresentation) {
        model.presentation = presentation
    }

    func hide(completion: (() -> Void)? = nil) {
        revealID = UUID()
        let id = UUID()
        dismissID = id
        withAnimation(.easeOut(duration: RingMotion.settleDuration)) {
            model.beginDismissal()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + RingMotion.settleDuration) { [weak self] in
            guard let self, self.dismissID == id else { return }
            withAnimation(.easeInOut(duration: RingMotion.collapseDuration)) {
                self.model.dismissal?.progress = 1
            }
        }
        if model.dismissal?.position != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + RingMotion.finalBubbleDelay) { [weak self] in
                guard let self, self.dismissID == id else { return }
                withAnimation(.easeOut(duration: RingMotion.finalBubbleDuration)) {
                    self.model.dismissal?.removesFinalBubble = true
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + RingMotion.completionDelay) { [weak self] in
            if let self, self.dismissID == id {
                self.host.hide()
                withTransaction(Transaction(animation: nil)) {
                    self.model.clearVisuals()
                }
            }
            completion?()
        }
    }
}
