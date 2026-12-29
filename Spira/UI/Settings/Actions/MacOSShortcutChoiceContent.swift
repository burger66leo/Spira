import SwiftUI

struct MacOSShortcutChoiceContent: View {
    @Bindable var model: MacOSShortcutCatalogModel
    let catalog: SettingsMacOSShortcutCatalog
    let selected: String
    let choose: (String) -> Void
    @State private var search = ""
    private var names: [String] { Array(Set(model.names)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }.filter { search.isEmpty || $0.localizedStandardContains(search) } }
    var body: some View {
        SpiraPickerSurface {
            SpiraPageHeader(L10n.Settings.macOSShortcutTarget, density: .compact) {
                Button { Task { await model.refresh(catalog, force: true) } } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 32, height: 32).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(L10n.Settings.refreshShortcuts)
                    .help(L10n.Settings.refreshShortcuts)
            }
        } content: {
            VStack(alignment: .leading, spacing: 12) {
                SpiraSearchField(prompt: L10n.Settings.searchShortcuts, text: $search)
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(names, id: \.self) { name in
                            Button { choose(name) } label: {
                                HStack {
                                    Image(systemName: "square.stack.3d.up")
                                    Text(verbatim: name).lineLimit(1)
                                    Spacer()
                                    if name == selected { Image(systemName: "checkmark") }
                                }.padding(8).contentShape(Rectangle())
                            }.buttonStyle(.plain).disabled(model.names.filter { $0 == name }.count != 1)
                        }
                        if names.isEmpty && model.error == nil { Text(model.loaded ? L10n.Settings.noMatchingShortcuts : L10n.Settings.loadingShortcuts).font(.caption) }
                    }
                }
                if let error = model.error { Text(verbatim: error).font(.caption).foregroundStyle(SpiraColors.warningContent) }
                if Set(model.names).count != model.names.count { Text(L10n.System.macOSShortcutAmbiguous).font(.caption).foregroundStyle(SpiraColors.warningContent) }
            }.frame(height: 300)
        }
    }
}

#if DEBUG
enum MacOSShortcutCanvasFixture {
    static let catalog = SettingsMacOSShortcutCatalog(load: { ["Reading", "Focus", "Quick note"] })
}
#Preview("Action · macOS Shortcut") {
    ActionEditorView(macOSShortcuts: MacOSShortcutCanvasFixture.catalog,
        action: .init(name: "Focus", icon: "square.stack.3d.up", configuration: .macOSShortcut("Focus")),
        onChange: { _ in true }, onClose: {})
}
#endif
