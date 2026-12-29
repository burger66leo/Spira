import SwiftUI

struct CommandRingView: View {
    var model: CommandRingModel
    var backdropContext: FeedbackSampling = .window
    var backdrop: FeedbackBackdropStyle = .dial
    var pointerResponse = 0.12
    var pointerDamping = 0.9
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let presentation = model.presentation
        let reveal = reduceMotion ? 1.0 : model.reveal
        let selectedPosition = presentation.selectedIndex.map(DialSelection.position(forAction:)) ?? 0
        let dismissal = model.dismissal?.progress ?? 0
        FeedbackSurface(plan: model.plan(backdrop: backdrop), context: backdropContext,
            reveal: CGFloat(reveal), dismissalProgress: CGFloat(dismissal)) {
            ZStack {
                GlassBubbleSurface(presentation: presentation, reveal: reveal,
                                   selectedPosition: selectedPosition,
                                   dismissal: model.dismissal,
                                   appearance: model.appearance,
                                   reduceMotion: reduceMotion)

                Circle()
                    .fill(presentation.selectedIndex == nil ? FloatingFeedbackStyle.secondary : FloatingFeedbackStyle.accent)
                    .frame(width: 7, height: 7)
                    .position(BubbleLayout.pointerPoint(forTravel: presentation.dialTravel, reveal: reveal,
                                                        appearance: model.appearance, handedness: presentation.handedness))
                    .opacity(RingMotion.pointerOpacity(reveal: reveal, dismissal: dismissal))
                    .animation(reduceMotion ? nil : .spring(response: pointerResponse, dampingFraction: pointerDamping), value: presentation.dialTravel)

                selectedLabel(presentation)
                    .opacity(RingMotion.contentOpacity(reveal: reveal) * RingMotion.dismissalOpacity(dismissal))
            }
        }
        .environment(\.preparedIconGeometry, model.geometry)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(presentation.selectedItem.map { Text(verbatim: $0.action.displayName) } ?? Text(L10n.System.cancelAccessibility))
    }

    private func selectedLabel(_ presentation: RingPresentation) -> some View {
        let item = presentation.selectedItem
        return HStack(spacing: 6) {
            Group {
                if let item { SpiraNameText(item.action) }
                else { Text(L10n.Common.cancel) }
            }
                .font(.system(size: 13, weight: .medium, design: .rounded))
            if presentation.debugMode {
                Text(L10n.System.debug)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(FloatingFeedbackStyle.secondary)
            }
        }
        .lineLimit(1)
        .shadow(color: .black.opacity(0.45), radius: 5)
        .feedbackFrame(DialFeedbackLayout.labelFrame(appearance: model.appearance, labelAbove: model.labelAbove))
    }

}

/// Embed the production Dial at its authored size, trimming only its host canvas.
/// The component's own geometry owns the crop; callers do not duplicate arc bounds.
struct CommandRingInlineView: View {
    let model: CommandRingModel
    var body: some View {
        let plan = model.plan()
        let bounds = plan.component.bodyFrame.insetBy(dx: -12, dy: -12)
        CommandRingView(model: model, backdropContext: .none)
            .offset(x: -plan.canvas.contentOrigin.x - bounds.minX,
                    y: -plan.canvas.contentOrigin.y - bounds.minY)
            .frame(width: bounds.width, height: bounds.height, alignment: .topLeading)
            .clipped()
    }
}
