import SwiftUI

/// Track supplies content only; FeedbackContent owns header placement for both axes.
struct GestureFeedbackTitle: View {
    let track: TrackInteractionPresentation
    var body: some View {
        HStack(spacing: 8) {
            if let action = track.action {
                let style = FloatingFeedbackStyle.iconStyle(.resolve(enabled: action.isEnabled, waiting: false, selected: track.selectedStage != 0))
                SpiraIcon(action.icon, size: 16, foreground: style.foreground).opacity(style.glyphOpacity)
                SpiraNameText(action).lineLimit(track.axis == .vertical ? 2 : 1)
                    .multilineTextAlignment(track.axis == .vertical ? .center : .leading)
            }
        }
        .font(.callout.weight(.semibold))
        .foregroundStyle(FloatingFeedbackStyle.primary)
    }
}

struct GestureFeedbackReadout: View {
    let detailText: String?
    var body: some View {
            Text(verbatim: detailText ?? " ")
                .font(.callout.monospacedDigit().weight(.medium))
                .foregroundStyle(FloatingFeedbackStyle.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
    }
}
