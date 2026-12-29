import SwiftUI

/// App selection occupies the header; the full collection lives in a searchable popover.
struct AppProfileHeader: View {
    @Environment(\.settingsAppIcons) private var appInfo
    #if DEBUG
    @Environment(\.showAppProfileListInPreview) private var showListInPreview
    #endif
    let profiles: [AppProfile]
    @Binding var selection: String
    let onAdd: () -> Void
    let onRemove: (String) -> Void
    let onEnable: (String, Bool) -> Void
    @State private var showingProfiles = false
    @State private var query = ""

    private var selected: AppProfile? { profiles.first { $0.id == selection } }
    private func name(_ profile: AppProfile) -> Text {
        Text(verbatim: appInfo.displayName(for: profile))
    }

    var body: some View {
        HStack(spacing: 12) {
            if let selected { name(selected).font(.headline).lineLimit(1) }
            Spacer(minLength: 24)
            HStack(spacing: 8) {
                ForEach(AppProfilePickerState.visibleProfiles(profiles, selectedID: selection)) { profile in
                    AppProfileHeaderButton(profile: profile, selected: profile.id == selection) {
                        selection = profile.id
                    }
                    .contextMenu { applicationActions(for: profile) }
                }
            }
            Button { showingProfiles.toggle() } label: {
                Image(systemName: "list.bullet").frame(width: 36, height: 40)
            }
            .help(L10n.Settings.browseApplications)
            .accessibilityLabel(L10n.Settings.browseApplications)
            .popover(isPresented: $showingProfiles) { profileList }
        }
        .buttonStyle(.plain)
        .frame(height: 40)
        .padding(.horizontal, 24).padding(.vertical, 14)
        .onChange(of: showingProfiles) { if showingProfiles { query = "" } }
        .onChange(of: selection) {
            showingProfiles = false
        }
        #if DEBUG
        .task {
            if showListInPreview { showingProfiles = true }
        }
        #endif
    }

    private var profileList: some View {
        let filtered = AppProfilePickerState.matchingProfiles(profiles, query: query,
            allAppsName: String(localized: L10n.Settings.allApps), applicationName: appInfo.name)
        return SpiraPickerSurface {
            SpiraPageHeader(L10n.Settings.applications, density: .compact) {
                if let selected {
                    Menu { applicationActions(for: selected) } label: { Image(systemName: "ellipsis").frame(width: 32, height: 32).contentShape(Rectangle()) }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .help(L10n.Settings.applicationActions)
                        .accessibilityLabel(L10n.Settings.applicationActions)
                }
            }
        } content: {
            VStack(alignment: .leading, spacing: 12) {
                SpiraSearchField(prompt: L10n.Settings.searchApplications, text: $query, focusesOnAppear: true)
                if filtered.isEmpty {
                    ContentUnavailableView.search(text: query).frame(height: 180)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(filtered) { profile in
                                Button {
                                    selection = profile.id
                                    showingProfiles = false
                                } label: {
                                    HStack(spacing: 12) {
                                        AppProfileIcon(profile: profile, size: 24)
                                        VStack(alignment: .leading, spacing: 3) {
                                            name(profile).lineLimit(1)
                                            if !profile.isEnabled {
                                                Text(L10n.Common.disabled).font(.caption)
                                                    .foregroundStyle(SpiraColors.contentSecondary)
                                            }
                                        }
                                        Spacer()
                                        if profile.id == selection { Image(systemName: "checkmark") }
                                    }
                                    .foregroundStyle(SpiraColors.contentPrimary)
                                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                                    .background(profile.id == selection ? SpiraColors.accentContainer : .clear,
                                        in: RoundedRectangle(cornerRadius: 8))
                                    .contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                    .accessibilityAddTraits(profile.id == selection ? .isSelected : [])
                            }
                        }
                    }.frame(height: min(400, CGFloat(filtered.count) * 52))
                }
            }
        } footer: {
            VStack(spacing: 4) {
                Divider()
                Button {
                    showingProfiles = false
                    onAdd()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "plus").frame(width: 24)
                            .accessibilityHidden(true)
                        Text(L10n.Settings.addApplication)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(SpiraColors.accentContent)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder private func applicationActions(for profile: AppProfile) -> some View {
        Toggle(L10n.Common.enabled, isOn: Binding(get: { profile.isEnabled }, set: {
            onEnable(profile.id, $0)
        }))
        if !profile.isDefault {
            Divider()
            Button(L10n.Settings.removeApplication, role: .destructive) { onRemove(profile.id) }
        }
    }



}

private struct AppProfileHeaderButton: View {
    @Environment(\.settingsAppIcons) private var appInfo
    let profile: AppProfile
    let selected: Bool
    let action: () -> Void
    @State private var hovered = false

    private var name: Text { Text(verbatim: appInfo.displayName(for: profile)) }

    var body: some View {
        Button(action: action) {
            AppProfileIcon(profile: profile, size: 30)
                .opacity(profile.isEnabled ? (hovered ? 0.8 : 1) : 0.45)
                .frame(width: 40, height: 40)
                .overlay(alignment: .bottom) {
                    if selected {
                        Capsule().fill(SpiraColors.accentFill).frame(width: 12, height: 3).offset(y: 4)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain).help(name).accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .onHover { hovered = $0 }
    }
}

#if DEBUG
extension EnvironmentValues {
    @Entry var showAppProfileListInPreview = false
}

#Preview("App Header") {
    @Previewable @State var selection = AppProfile.defaultID
    AppProfileHeader(profiles: SpiraConfiguration.withSampleAppDials.profiles, selection: $selection,
        onAdd: {}, onRemove: { _ in }, onEnable: { _, _ in })
        .environment(\.settingsAppIcons, SettingsAppIconCanvasFixture.source)
        .frame(width: 1024).background(SpiraColors.canvas)
}

#Preview("App Header · Many Applications") {
    @Previewable @State var selection = "preview-29"
    let profiles = [SpiraConfiguration.demo.defaultProfile] + (0..<30).map { index in
        AppProfile(id: "preview-\(index)", bundleIdentifier: "com.example.preview\(index)",
            isEnabled: index % 3 != 0)
    }
    AppProfileHeader(profiles: profiles, selection: $selection,
        onAdd: {}, onRemove: { _ in }, onEnable: { _, _ in })
        .frame(width: 720).background(SpiraColors.canvas)
}
#endif
