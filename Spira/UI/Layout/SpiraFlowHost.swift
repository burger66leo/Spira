import SwiftUI

private struct SpiraFlowBackKey: EnvironmentKey { static let defaultValue: (() -> Void)? = nil }
private struct SpiraFlowCancelKey: EnvironmentKey { static let defaultValue: (() -> Void)? = nil }
private extension EnvironmentValues {
    var spiraFlowBack: (() -> Void)? {
        get { self[SpiraFlowBackKey.self] } set { self[SpiraFlowBackKey.self] = newValue }
    }
    var spiraFlowCancel: (() -> Void)? {
        get { self[SpiraFlowCancelKey.self] } set { self[SpiraFlowCancelKey.self] = newValue }
    }
}

/// One typed history drives both the shared page stack and the Back command.
/// No nested native stack or second routing history is maintained.
struct SpiraFlowHost<Route: Hashable, Root: View, Destination: View>: View {
    @Binding var path: [Route]
    var cancel: (() -> Void)? = nil
    @ViewBuilder let root: () -> Root
    @ViewBuilder let destination: (Route) -> Destination
    var body: some View {
        SpiraPageStack(pages: [nil] + path.map(Optional.some)) { route in
            if let route { destination(route) } else { root() }
        }
        .environment(\.spiraFlowBack, { if !path.isEmpty { path.removeLast() } })
        .environment(\.spiraFlowCancel, cancel)
    }
}

private struct SpiraFlowPage: ViewModifier {
    let title: LocalizedStringResource
    let showsBack: Bool
    let showsCancellation: Bool
    @Environment(\.spiraFlowBack) private var back
    @Environment(\.spiraFlowCancel) private var cancel
    @Environment(\.settingsSurfaceHierarchy) private var surface
    func body(content: Content) -> some View {
        VStack(spacing: 0) {
            SpiraPageHeader(title, back: showsBack ? back : nil)
                .padding(.horizontal, 24).padding(.vertical, 8)
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if showsCancellation, let cancel {
                SpiraActionBar { Button(L10n.Common.cancel, action: cancel).keyboardShortcut(.cancelAction) }
            }
        }
        .background(surface.background)
    }
}
extension View {
    func spiraFlowPage(_ title: LocalizedStringResource, showsBack: Bool = true, showsCancellation: Bool = true) -> some View {
        modifier(SpiraFlowPage(title: title, showsBack: showsBack, showsCancellation: showsCancellation))
    }
}

#if DEBUG
#Preview("Flow · Retained search and reverse transition") {
    @Previewable @State var path: [Int] = []
    @Previewable @State var query = ""
    SpiraFlowHost(path: $path) {
        Button { path.append(1) } label: {
            SpiraSearchEntry(prompt: L10n.Settings.searchFunctions, query: query)
        }.buttonStyle(.plain).padding(20)
            .spiraFlowPage(L10n.Settings.chooseFunction, showsBack: false)
    } destination: { _ in
        VStack {
            SpiraSearchField(prompt: L10n.Settings.searchFunctions, text: $query, focusesOnAppear: true)
            Spacer()
        }.padding(20).spiraFlowPage(L10n.Settings.searchFunctions)
    }
    .frame(width: 560, height: 620)
}
#endif
