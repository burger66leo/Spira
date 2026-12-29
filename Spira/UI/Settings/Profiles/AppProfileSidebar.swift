import SwiftUI

struct AppProfileSidebar: View {
    @Environment(\.settingsAppIcons) private var appInfo
    let profiles: [AppProfile]
    @Binding var selection: String
    let onAdd: () -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Spira", systemImage: "circle.hexagongrid.fill").font(.title2.bold()).padding(.horizontal, 16)
            Text(L10n.Settings.applications).font(.caption.bold()).foregroundStyle(SpiraColors.contentSecondary).padding(.horizontal, 16)
            List(selection: $selection) {
                ForEach(profiles) { item in
                    HStack(spacing: 10) {
                        AppProfileIcon(profile: item)
                        VStack(alignment: .leading, spacing: 3) {
                            (item.isDefault ? Text(L10n.Settings.allApps) : Text(verbatim: appInfo.displayName(for: item))).lineLimit(1).truncationMode(.tail)
                            Text(item.isDefault ? L10n.Settings.defaultSettings : item.isEnabled ? L10n.Settings.appSettings : L10n.Common.disabled)
                                .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                        }
                    }.padding(.vertical, 5).tag(item.id)
                }
            }.listStyle(.sidebar)
            Button { onAdd() } label: { Label(L10n.Settings.addApplication, systemImage: "plus") }
                .buttonStyle(.plain).padding(.horizontal, 16)
            if selection != AppProfile.defaultID {
                Button(L10n.Settings.removeApplication, role: .destructive) { onRemove() }
                    .buttonStyle(.plain).padding(.horizontal, 16)
            }
        }.padding(.vertical, 22)
        .background(SpiraColors.surface)
    }

}
