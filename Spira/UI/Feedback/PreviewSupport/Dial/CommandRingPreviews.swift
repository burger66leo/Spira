#if DEBUG
import SwiftUI
private struct CommandRingRotationPreview: View {
    @State private var model = CommandRingPreviewFixtures.model()
    @State private var replay = UUID()

    var body: some View {
        VStack(spacing: 0) {
            CommandRingView(model: model, backdropContext: .systemMaterial)
                .background { GesturePreviewBackdrop() }
            Button { replay = UUID() } label: { Image(systemName: "arrow.counterclockwise") }
                .accessibilityLabel(L10n.Settings.resetDisplay)
        }
        .padding(.bottom, 24)
        .task(id: replay) {
            model.presentation.selectedIndex = nil
            model.presentation.dialTravel = 0
            do {
                for frame in 0...60 {
                    try Task.checkCancellation()
                    model.presentation = CommandRingPreviewFixtures.presentation(travel: Double(frame) / 60)
                    try await Task.sleep(for: .milliseconds(33))
                }
            } catch { }
        }
    }
}

#Preview("Dial · Rotate · Live transition") {
    CommandRingRotationPreview()
}

#Preview("Dial · Rotate · Dark") {
    CommandRingRotationPreview().preferredColorScheme(.dark)
}

#Preview("Dial · Mirrored hands · Selection") {
    HStack(spacing: 0) {
        ForEach(DialHandedness.allCases, id: \.self) { handedness in
            let model = CommandRingPreviewFixtures.model()
            let _ = model.presentation = CommandRingPreviewFixtures.presentation(travel: 0.6)
            let _ = model.presentation.handedness = handedness
            CommandRingView(model: model, backdropContext: .systemMaterial)
                .background { GesturePreviewBackdrop() }
        }
    }
}

#endif
