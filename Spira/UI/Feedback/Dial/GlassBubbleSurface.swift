import SwiftUI

/// The six bubbles, icons, and native Liquid Glass share one SwiftUI tree.
struct GlassBubbleSurface: View {
    let presentation: RingPresentation
    let reveal: Double
    let selectedPosition: Int
    let dismissal: RingDismissalPresentation?
    let appearance: RingAppearance
    let reduceMotion: Bool

    @Namespace private var glassSpace

    var body: some View {
        GlassEffectContainer(spacing: 4) {
            ZStack {
                if dismissal == nil {
                    Color.clear
                        .frame(width: appearance.pivotDiameter, height: appearance.pivotDiameter)
                        .feedbackGlass(in: Circle())
                        .glassEffectID("pivot", in: glassSpace)
                        .shadow(color: FloatingFeedbackStyle.shadow, radius: 5, y: 3)
                        .accessibilityHidden(true)
                        .position(BubbleLayout.center)
                }
                ForEach(0..<(presentation.items.count + 1), id: \.self) { position in
                    if dismissal == nil || (dismissal?.position == position && dismissal?.removesFinalBubble == false) {
                        slot(at: position)
                    }
                }
            }
            .frame(width: BubbleLayout.panelSide, height: BubbleLayout.panelSide)
        }
        .frame(width: BubbleLayout.panelSide, height: BubbleLayout.panelSide)
    }

    private func slot(at position: Int) -> some View {
        let selected = position == selectedPosition
        let closingProgress = min(1, max(0, dismissal?.progress ?? 0))
        let scale: CGFloat = reduceMotion ? 1 :
            (dismissal != nil && dismissal?.position == position
             ? 1.18 - 0.96 * closingProgress
             : (selected ? 1.07 : 1))
        let current = DialSelection.actionIndex(for: position,
                                               actionCount: presentation.items.count)
            .flatMap { presentation.item(at: $0) }
        let style = FloatingFeedbackStyle.iconStyle(.resolve(enabled: current?.action.isEnabled ?? true, waiting: false, selected: selected))
        return SpiraIcon(current?.icon ?? "xmark", size: appearance.iconSize, foreground: style.foreground)
            .opacity(style.glyphOpacity)
            .font(.system(size: appearance.iconSize, weight: .medium))
            .foregroundStyle(selected ? FloatingFeedbackStyle.accent : FloatingFeedbackStyle.primary)
            .accessibilityLabel(current.map { Text(verbatim: $0.action.displayName) }
                ?? Text(L10n.Common.cancel))
            .scaleEffect(scale, anchor: .center)
            .frame(width: appearance.bubbleDiameter * scale,
                   height: appearance.bubbleDiameter * scale)
            .feedbackGlass(in: Circle())
            .glassEffectID(position, in: glassSpace)
            .glassEffectTransition(.materialize)
            .shadow(color: FloatingFeedbackStyle.shadow, radius: 5, y: 3)
            .animation(reduceMotion ? nil : .smooth(duration: 0.12), value: selected)
            .position(BubbleLayout.dismissedPoint(for: Double(position), reveal: reveal,
                                                  closingPosition: dismissal?.position,
                                                  progress: dismissal?.progress ?? 0, appearance: appearance,
                                                  actionCount: presentation.items.count, handedness: presentation.handedness))
            .opacity(RingMotion.contentOpacity(reveal: reveal))
    }

}
