import SwiftUI

/// Model readiness is local to this viewport; the rest of Settings stays interactive.
struct TrackpadLoadingView: View {
    var body: some View {
        ProgressView()
            .controlSize(.small)
            .accessibilityLabel(Text(L10n.Settings.loadingModel))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#if DEBUG
#Preview("Trackpad · Loading") {
    TrackpadLoadingView().frame(width: 640, height: 460).background(SpiraColors.trackpadBackdrop)
}
#endif
