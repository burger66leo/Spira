#if DEBUG
import SwiftUI

#Preview("Gesture · Edge · Active") {
    VStack(spacing: 16) {
        let ready = GestureFeedbackFixture.track()
        GestureFeedbackView(state: ready, backdropContext: .systemMaterial).frame(width: ready.viewportSize.width, height: ready.viewportSize.height)
    }.padding(20).background { GesturePreviewBackdrop() }
}

#Preview("Gesture · Stage · Horizontal") {
    VStack(spacing: 16) {
        let ready = GestureFeedbackFixture.track(staged: true)
        GestureFeedbackView(state: ready, backdropContext: .systemMaterial).frame(width: ready.viewportSize.width, height: ready.viewportSize.height)
    }.padding(20).background { GesturePreviewBackdrop() }
}

#Preview("Gesture · Stage · Safe center and density · 1–5") {
    ScrollView {
        VStack(spacing: 16) {
            ForEach(1...5, id: \.self) { count in
                let state = GestureFeedbackFixture.track(staged: true, stageCount: count)
                GestureFeedbackView(state: state, backdropContext: .systemMaterial)
                    .frame(width: state.viewportSize.width, height: state.viewportSize.height)
            }
        }
    }
    .background { GesturePreviewBackdrop() }
}

#Preview("Gesture · Vertical Stage · Safe center and density · 1–5") {
    ScrollView(.horizontal) {
        HStack(spacing: 16) {
            ForEach(1...5, id: \.self) { count in
                let state = GestureFeedbackFixture.track(vertical: true, staged: true, stageCount: count)
                GestureFeedbackView(state: state, backdropContext: .systemMaterial)
                    .frame(width: state.viewportSize.width, height: state.viewportSize.height)
            }
        }
    }
    .background { GesturePreviewBackdrop() }
}

#Preview("Gesture · Vertical · Edge & Stage") {
    HStack(spacing: 16) {
        ForEach([false, true], id: \.self) { staged in
            VStack(spacing: 16) {
                let ready = GestureFeedbackFixture.track(vertical: true, staged: staged)
                GestureFeedbackView(state: ready, backdropContext: .systemMaterial).frame(width: ready.viewportSize.width, height: ready.viewportSize.height)
            }
        }
    }.padding(20).background { GesturePreviewBackdrop() }
}

#Preview("Gesture · Tap · Release") {
    VStack(spacing: 16) {
            let state = GestureFeedbackFixture.track()
            let _ = state.track?.isTap = true
            GestureFeedbackView(state: state, backdropContext: .systemMaterial).frame(width: state.viewportSize.width, height: state.viewportSize.height)
    }.padding(20).background { GesturePreviewBackdrop() }
}
#Preview("Gesture · Edge · Shared axis style") {
    HStack(spacing: 24) {
        ForEach([false, true], id: \.self) { vertical in
            let state = GestureFeedbackFixture.track(vertical: vertical)
            GestureFeedbackView(state: state, backdropContext: .systemMaterial)
                .frame(width: state.viewportSize.width, height: state.viewportSize.height)
        }
    }
    .padding(24)
    .background { GesturePreviewBackdrop() }
}

#Preview("Gesture · Content slots · Accessory") {
    let state = GestureFeedbackFixture.track()
    let track = state.track!
    let base = state.controlLayout
    let layout = FeedbackContentLayout(contentSize: base.contentSize, controlFrame: base.capsuleFrame,
        interactionAnchor: base.interactionCenter, arrangement: .inline, slots: [.title, .readout, .accessory])
    FeedbackSurface(plan: .init(component: layout.component()), context: .systemMaterial) {
        FeedbackContent(layout: layout) {
            GestureFeedbackTitle(track: track)
        } readout: {
            GestureFeedbackReadout(detailText: state.detail)
        } control: {
            GestureFeedbackSurface()
        } accessory: {
            Image(systemName: "hand.draw").foregroundStyle(FloatingFeedbackStyle.secondary)
        }
    }
    .background { GesturePreviewBackdrop() }
}

#Preview("Gesture · Pull · Opaque caps and both axes") {
    HStack {
        ForEach([false, true], id: \.self) { vertical in
            VStack {
                ForEach([0.0, 0.25, 0.5, 0.75, 1.0], id: \.self) { position in
                    let state = GestureFeedbackFixture.track(vertical: vertical)
                    let _ = GestureFeedbackFixture.navigate(state, position: position, selectedStage: 0)
                    GestureFeedbackView(state: state, backdropContext: .systemMaterial)
                }
            }
        }
    }
    .background { GesturePreviewBackdrop() }
}

#Preview("Gesture · Pull · Continuous onset") {
    VStack(spacing: 16) {
        ForEach([false, true], id: \.self) { vertical in
            HStack(spacing: 24) {
                ForEach([0.0, 12, 23.9, 24, 24.1, 36, 48, 72], id: \.self) { distance in
                    VStack {
                        Text(distance, format: .number.precision(.fractionLength(1))).monospacedDigit()
                        GestureElasticPullShape(anchor: CGPoint(x: 24, y: 24),
                            tip: CGPoint(x: vertical ? 24 : 24 + distance, y: vertical ? 24 + distance : 24),
                            vertical: vertical)
                            .fill(FloatingFeedbackStyle.pullReady)
                            .frame(width: vertical ? 48 : 120, height: vertical ? 120 : 48)
                    }
                }
            }
        }
    }
    .padding(24)
    .background { GesturePreviewBackdrop() }
}

struct GestureFeedbackPreviewScene: View {
    let vertical: Bool
    let staged: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var state: GestureFeedbackState
    @State private var replay: UUID?
    @State private var dragOrigin: Double?
    @State private var manual = false
    @State private var displacement = 0.0
    @State private var feedbackSession: TrackFeedbackSimulationSession
    private var binding: GestureBinding { GestureFeedbackFixture.binding(vertical: vertical, staged: staged) }

    init(vertical: Bool, staged: Bool) {
        self.vertical = vertical
        self.staged = staged
        guard let snapshot = GestureFeedbackFixture.binding(vertical: vertical, staged: staged).resolvedSnapshot else {
            preconditionFailure("Preview requires a resolved gesture.")
        }
        _feedbackSession = State(initialValue: .init(binding: snapshot))
        _state = State(initialValue: GestureFeedbackFixture.track(vertical: vertical, staged: staged))
        _displacement = State(initialValue: GestureFeedbackFixture.sampleDisplacement(
            binding: GestureFeedbackFixture.binding(vertical: vertical, staged: staged), staged: staged))
    }

    var body: some View {
        VStack(spacing: 20) {
            GestureFeedbackView(state: state, backdropContext: .systemMaterial)
                .frame(width: state.viewportSize.width, height: state.viewportSize.height)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        manual = true
                        if dragOrigin == nil { dragOrigin = displacement }
                        let translation = binding.axis.gestureTranslation(value.translation)
                        let movement = state.controlLayout.dragDisplacement(translation: Double(translation))
                        displacement = (dragOrigin ?? 0) + movement
                        GestureFeedbackFixture.drag(state, displacement: displacement, session: &feedbackSession)
                    }
                    .onEnded { _ in
                        dragOrigin = nil
                        withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.72)) {
                            displacement = 0; feedbackSession.reset()
                            GestureFeedbackFixture.drag(state, displacement: 0, session: &feedbackSession)
                        }
                    })
            HStack(spacing: 12) {
                Button { manual = false; replay = UUID() } label: { Image(systemName: "arrow.counterclockwise") }
                    .accessibilityLabel(L10n.Settings.resetDisplay)
            }
        }
        .padding(24)
        .background { GesturePreviewBackdrop() }
        .task(id: replay) {
            guard replay != nil else { return } // Stay inspectable until an explicit replay.
            let fixture = GestureFeedbackFixture.track(vertical: vertical, staged: staged)
            state.track = fixture.track; state.detail = nil
            displacement = 0; feedbackSession.reset()
            do {
                for _ in 0...40 {
                    try Task.checkCancellation()
                    if manual { return }
                    displacement += staged ? 0.01 : binding.fullRangeDistance / 40
                    GestureFeedbackFixture.drag(state, displacement: displacement, session: &feedbackSession)
                    try await Task.sleep(for: .milliseconds(40))
                }
            } catch { }
        }
    }
}

#Preview("Gesture · Edge · Live transition") {
    GestureFeedbackPreviewScene(vertical: false, staged: false)
}
#Preview("Gesture · Stage · Live transition") {
    GestureFeedbackPreviewScene(vertical: false, staged: true)
}
#Preview("Gesture · Vertical Stage · Live transition · Dark") {
    GestureFeedbackPreviewScene(vertical: true, staged: true).preferredColorScheme(.dark)
}
#endif

#if DEBUG
#Preview("Top shuttle · Requested tiers · Memory only") {
    HStack(spacing: 20) {
        ForEach([-0.35, 0, 0.35], id: \.self) { displacement in
            let state = GestureFeedbackFixture.shuttle(displacement: displacement)
            GestureFeedbackView(state: state, backdropContext: .systemMaterial)
                .frame(width: state.viewportSize.width, height: state.viewportSize.height)
        }
    }.padding(24)
}
#endif
