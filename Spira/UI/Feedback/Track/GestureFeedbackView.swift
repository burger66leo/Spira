import SwiftUI

// Composition only: the surface, track and moving marker own their rendering.
struct GestureFeedbackView: View {
    var state: GestureFeedbackState
    var tuning: GestureFeedbackTuning = .standard
    var backdropContext: FeedbackSampling = .window
    var backdrop: FeedbackBackdropStyle = .standard

    var body: some View {
        if let track = state.track {
            let layout = state.controlLayout
            FeedbackSurface(plan: state.plan(backdrop: backdrop), context: backdropContext) {
                FeedbackContent(layout: layout.contentLayout) {
                    GestureFeedbackTitle(track: track)
                } readout: {
                    GestureFeedbackReadout(detailText: state.detail)
                } control: {
                    ZStack {
                        GestureFeedbackSurface()
                        if track.isTap {
                            Image(systemName: "checkmark").font(.title2.weight(.semibold))
                                .foregroundStyle(FloatingFeedbackStyle.secondary)
                                .feedbackFrame(layout.tapIndicatorFrame.offsetBy(dx: -layout.capsuleFrame.minX,
                                                                                dy: -layout.capsuleFrame.minY))
                        } else {
                            GestureFeedbackRail(track: track, tuning: tuning)
                                .feedbackFrame(layout.railFrame.offsetBy(dx: -layout.capsuleFrame.minX,
                                                                       dy: -layout.capsuleFrame.minY))
                        }
                    }
                } accessory: {
                    EmptyView()
                }
            }
            .environment(\.preparedIconGeometry, state.geometry)
            .accessibilityElement(children: .combine)
            .accessibilityHint(track.isTap ? L10n.System.gestureRelease : L10n.System.gestureReadySlide)
        }
    }

}

#if DEBUG
#Preview("Gesture · Edge · Capsule") {
    GestureFeedbackPreviewScene(vertical: false, staged: false)
}
#endif
