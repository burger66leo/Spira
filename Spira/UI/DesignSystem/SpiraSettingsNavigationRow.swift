import SwiftUI

/// A card owns its outside inset; independent rows own their surrounding gap.
enum SpiraSettingsNavigationPlacement { case standalone, section }
private struct SpiraSettingsNavigationPlacementKey: EnvironmentKey {
    static let defaultValue = SpiraSettingsNavigationPlacement.standalone
}
extension EnvironmentValues {
    var spiraSettingsNavigationPlacement: SpiraSettingsNavigationPlacement {
        get { self[SpiraSettingsNavigationPlacementKey.self] }
        set { self[SpiraSettingsNavigationPlacementKey.self] = newValue }
    }
}

/// A navigation affordance with a full-width hit target, composed from settings content.
struct SpiraSettingsNavigationRow<Content: View>: View {
    @Environment(\.spiraSettingsNavigationPlacement) private var placement
    let action: () -> Void
    private let content: Content

    init(action: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.action = action
        self.content = content()
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                content.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(SpiraColors.contentTertiary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.vertical, placement == .standalone ? 6 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension SpiraSettingsNavigationRow where Content == SpiraSettingsRow<EmptyView> {
    init(_ title: LocalizedStringResource, subtitle: LocalizedStringResource? = nil,
         systemImage: String, action: @escaping () -> Void) {
        self.init(action: action) {
            SpiraSettingsRow(title, subtitle: subtitle, systemImage: systemImage) { EmptyView() }
        }
    }
}

#if DEBUG
#Preview("Settings navigation") {
    VStack(spacing: 12) {
        SpiraSettingsNavigationRow(L10n.Settings.behaviorTemplate, subtitle: L10n.Settings.categoryWindows,
                                  systemImage: "square.stack", action: {})
        SpiraSettingsNavigationRow(L10n.Settings.categoryVolume, systemImage: "speaker.wave.2", action: {})
    }.padding(20).frame(width: 360).background(SpiraColors.surface)
}
#endif

#if DEBUG
#Preview("Navigation card · Compact rows") {
    SpiraSettingsSection(L10n.Settings.triggerAndFeedback, style: .navigation) {
        VStack(spacing: 0) {
            SpiraSettingsNavigationRow(L10n.Settings.triggerRegion, systemImage: "hand.point.up.left", action: {})
            SpiraSettingsNavigationRow(L10n.Settings.valueRange, systemImage: "arrow.left.and.right", action: {})
        }
    }.padding(16).frame(width: 360).background(SpiraColors.canvas)
}
#endif
