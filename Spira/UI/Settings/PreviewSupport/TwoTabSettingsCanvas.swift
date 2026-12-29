#if DEBUG
import SwiftUI

/// The shared production composition with an inert memory document and services.
@MainActor struct TwoTabSettingsCanvas: View {
    @State var fixture: TwoTabSettingsCanvasFixture
    init(fixture: TwoTabSettingsCanvasFixture? = nil) {
        _fixture = State(initialValue: fixture ?? TwoTabSettingsCanvasFixture())
    }
    var body: some View {
        SettingsPresentationView(model: fixture.model) {
            GeneralSettingsCanvasPreview(state: $fixture.general)
        }
        .environment(\.settingsAppIcons, SettingsAppIconCanvasFixture.source)
        .environment(\.trackpadPreviewRendering, true)
        .task { await fixture.prepare() }
    }
}
#Preview("Spira · Library to application") {
    TwoTabSettingsCanvas(fixture: TwoTabSettingsCanvasFixture(route: .library))
        .frame(width: 1024, height: 700)
}
#endif
