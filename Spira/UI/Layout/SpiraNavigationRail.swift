import SwiftUI

enum SpiraWorkspacePage: CaseIterable {
    case gestures, settings

    var title: LocalizedStringResource {
        switch self {
        case .gestures: L10n.Settings.canvasGestureTab
        case .settings: L10n.Settings.canvasDetailTab
        }
    }
    var icon: String {
        switch self {
        case .gestures: "hand.draw"
        case .settings: "gearshape"
        }
    }
}

/// Presents navigation intent; the workspace decides whether a draft allows the transition.
struct SpiraNavigationRail: View {
    let selection: SpiraWorkspacePage
    let onSelect: (SpiraWorkspacePage) -> Void

    var body: some View {
        VStack(spacing: 12) {
            ForEach(SpiraWorkspacePage.allCases, id: \.self) { page in
                Button { onSelect(page) } label: {
                    Label(page.title, systemImage: page.icon)
                        .labelStyle(.iconOnly)
                        .font(.system(size: 20, weight: selection == page ? .semibold : .regular))
                        .frame(width: 44, height: 44)
                        .fixedSize(horizontal: true, vertical: true)
                        .foregroundStyle(selection == page ? SpiraColors.accentContent : SpiraColors.contentSecondary)
                        .background(selection == page ? SpiraColors.neutralContainer : .clear, in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .help(Text(page.title))
                .accessibilityAddTraits(selection == page ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.top, SpiraWorkspaceMetrics.windowControlsHeight + 20)
        .padding(.bottom, 20)
        .frame(width: SpiraWorkspaceMetrics.navigationRailWidth)
        .frame(maxHeight: .infinity)
        .background(SpiraColors.surface)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Settings.navigation)
    }
}

#if DEBUG
#Preview("Navigation Rail · Light") {
    @Previewable @State var selection = SpiraWorkspacePage.gestures
    SpiraNavigationRail(selection: selection) { selection = $0 }
        .frame(height: 700)
        .preferredColorScheme(.light)
}

#Preview("Navigation Rail · Dark") {
    @Previewable @State var selection = SpiraWorkspacePage.settings
    SpiraNavigationRail(selection: selection) { selection = $0 }
        .frame(height: 700)
        .preferredColorScheme(.dark)
}
#endif
