import SwiftUI

/// Package operations also enter the ordinary native function picker.
struct PackageOperationCatalogView: View {
    let choices: [PackageOperationSelection]
    let choose: (PackageOperationSelection) -> Void
    var expandsPackages = false
    private var packages: [NativeContentPackage] {
        var seen = Set<String>()
        return choices.compactMap { seen.insert($0.package.id).inserted ? $0.package : nil }
    }
    var body: some View {
        if !choices.isEmpty {
            SpiraSettingsSection(L10n.Settings.packageOperations) {
                ForEach(packages) { unit in
                    if expandsPackages {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: unit.displayTitle).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                            operations(in: unit)
                        }
                    } else {
                        DisclosureGroup { operations(in: unit) } label: { Text(verbatim: unit.displayTitle) }
                    }
                }
            }
        }
    }
    private func operations(in unit: NativeContentPackage) -> some View {
        VStack(spacing: 0) {
            ForEach(choices.filter { $0.package.id == unit.id }, id: \.operationID) { selection in
                Button { choose(selection) } label: {
                    HStack(spacing: 10) {
                        SpiraSettingsIcon(action: selection.action)
                            .foregroundStyle(SpiraColors.contentSecondary)
                        SpiraNameText(selection.action)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(SpiraColors.contentTertiary)
                    }.padding(.vertical, 10).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }
}

extension PackageOperationSelection {
    func matchesSearch(_ query: String) -> Bool {
        [action.displayName, package.displayTitle, package.id, operationID]
            .contains { $0.localizedStandardContains(query) }
    }
}
