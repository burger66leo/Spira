import SwiftUI

struct ActionPresetForm: View {
    let title: LocalizedStringResource
    let initialName: String
    var presets: [SavedActionPreset] = []
    let save: (String, String?) async -> Bool
    let close: () -> Void
    @State private var name = ""
    @State private var replacement: String?
    @State private var submission = SettingsSubmissionLifecycle()
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SpiraPageHeader(title).padding(.horizontal, 24).padding(.top, 12)
            VStack(alignment: .leading, spacing: 16) {
                if !presets.isEmpty {
                    Picker(L10n.Settings.actionPresetDestination, selection: $replacement) {
                        Text(L10n.Settings.newActionPreset).tag(String?.none)
                        ForEach(presets) { preset in Text(verbatim: preset.name).tag(Optional(preset.id)) }
                    }
                    .onChange(of: replacement) { _, id in
                        name = presets.first { $0.id == id }?.name ?? initialName
                    }
                }
                SpiraSettingsRow(L10n.Settings.name, systemImage: "textformat") {
                    TextField(L10n.Settings.name, text: $name).textFieldStyle(.roundedBorder).frame(maxWidth: 260)
                }
                Text(L10n.Settings.actionPresetCopyHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                if submission.rejected { Text(L10n.Settings.rejectedChange).font(.caption).foregroundStyle(SpiraColors.warningContent) }
            }.padding(24)
            SpiraActionBar(isBusy: submission.isSaving) {
                Button(L10n.Common.cancel, action: close).keyboardShortcut(.cancelAction)
                Button(L10n.Common.save) { submission.submit(apply: { await save(name, replacement) }, finished: close) }
                    .keyboardShortcut(.defaultAction).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.frame(width: 520).fixedSize(horizontal: false, vertical: true)
        .background(SpiraColors.canvas).disabled(submission.isSaving).interactiveDismissDisabled(submission.isSaving)
        .onAppear { name = initialName; submission.enter() }.onDisappear { submission.leave() }
    }
}

struct ActionPresetListView: View {
    let presets: [SavedActionPreset]
    let capability: ActionCapability
    var raycastOnly = false
    let choose: (SavedActionPreset) -> Void
    let rename: (String, String) async -> Bool
    let remove: (String) async -> Bool
    @State private var query = ""
    @State private var renaming: SavedActionPreset?
    @State private var deleting: SavedActionPreset?
    @State private var submission = SettingsSubmissionLifecycle()
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SpiraSearchField(prompt: L10n.Settings.searchActionPresets, text: $query)
            Text(L10n.Settings.actionPresetCopyHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            ScrollView {
                VStack(spacing: 8) {
                    let matches = presets.filter { query.isEmpty || $0.name.localizedStandardContains(query) }
                    ForEach(matches) { preset in
                        HStack(alignment: .top, spacing: 12) {
                            Button { choose(preset) } label: {
                                HStack(spacing: 12) {
                                    SpiraSettingsIcon(action: preset.action, size: 40)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(verbatim: preset.name).font(.headline)
                                        Text(preset.action.type.label).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                                        if !preset.action.isConfigured {
                                            Text(L10n.Settings.notConfigured).font(.caption)
                                        } else if !preset.supports(capability: capability, raycastOnly: raycastOnly) {
                                            Text(L10n.Settings.incompatibleActionPreset).font(.caption)
                                        }
                                        if !preset.action.isEnabled { Text(L10n.Common.disabled).font(.caption) }
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right").accessibilityHidden(true)
                                }.padding(.vertical, 8).contentShape(Rectangle())
                            }.buttonStyle(.plain).disabled(!preset.supports(capability: capability, raycastOnly: raycastOnly))
                            Menu {
                                Button(L10n.Settings.renameActionPreset) { renaming = preset }
                                Button(L10n.Settings.deleteActionPreset, role: .destructive) { deleting = preset }
                            } label: { Image(systemName: "ellipsis").frame(width: 28, height: 36) }
                                .menuStyle(.borderlessButton).menuIndicator(.hidden).accessibilityLabel(L10n.Settings.actionPresetOptions)
                        }.padding(.horizontal, 12)
                    }
                    if matches.isEmpty {
                        Text(presets.isEmpty ? L10n.Settings.noActionPresets : L10n.Settings.noMatchingFunctions)
                            .foregroundStyle(SpiraColors.contentSecondary).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if submission.rejected { Text(L10n.Settings.rejectedChange).foregroundStyle(SpiraColors.warningContent) }
                }.padding(4)
            }
        }.padding(20).disabled(submission.isSaving)
        .sheet(item: $renaming) { preset in
            ActionPresetForm(title: L10n.Settings.renameActionPreset, initialName: preset.name,
                save: { name, _ in await rename(preset.id, name) }, close: { renaming = nil })
        }
        .confirmationDialog(L10n.Settings.deleteActionPreset, isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            if let preset = deleting {
                Button(L10n.Settings.deleteActionPreset, role: .destructive) {
                    submission.submit(apply: { await remove(preset.id) }, finished: { deleting = nil })
                }
            }
            Button(L10n.Common.cancel, role: .cancel) { deleting = nil }
        } message: { Text(L10n.Settings.actionPresetCopyHelp) }
        .onAppear { submission.enter() }.onDisappear { submission.leave() }
    }
}

#if DEBUG
#Preview("Action presets · Collection") {
    ActionPresetListView(presets: [.init(name: "Work website", action: .init(name: "Website", icon: "link", configuration: .openURL("https://example.com")))],
        capability: .oneShot, choose: { _ in }, rename: { _, _ in true }, remove: { _ in true })
        .frame(width: 560, height: 600)
}
#endif

#if DEBUG
enum ActionPresetCanvasFixture {
    static var presets: [SavedActionPreset] {
        [.init(id: "website", name: String(localized: L10n.Enums.openURL), action: .init(name: "Website", icon: "link", configuration: .openURL("https://example.com"))),
         .init(id: "volume", name: String(localized: L10n.Enums.volumeControl), action: .init(name: "Volume", icon: "speaker.wave.2", configuration: .volume)),
         .init(id: "raycast", name: String(localized: L10n.Enums.raycastCommand), action: .init(name: "Raycast", icon: "bolt", configuration: .needsLocalSetup(.raycastCommand), isEnabled: false))]
    }
}
#Preview("Action preset · Save") {
    ActionPresetForm(title: L10n.Settings.saveActionPreset, initialName: String(localized: L10n.Enums.openURL),
        presets: ActionPresetCanvasFixture.presets, save: { _, _ in true }, close: {})
}
#endif
