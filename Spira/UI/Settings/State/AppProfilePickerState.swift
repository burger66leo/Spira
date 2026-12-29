import Foundation

/// Pure presentation rules shared by the icon strip and its searchable list.
enum AppProfilePickerState {
    static func visibleProfiles(_ profiles: [AppProfile], selectedID: String) -> [AppProfile] {
        let ordered = profiles.filter(\.isDefault) + profiles.filter { !$0.isDefault }
        let limit = profiles.contains(where: \.isDefault) ? 5 : 4
        var visible = Array(ordered.prefix(limit))
        if let selected = ordered.first(where: { $0.id == selectedID }),
           !visible.contains(where: { $0.id == selectedID }) {
            visible[visible.count - 1] = selected
        }
        return visible
    }

    static func matchingProfiles(_ profiles: [AppProfile], query: String, allAppsName: String, applicationName: (String) -> String? = { _ in nil }) -> [AppProfile] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let ordered = profiles.filter(\.isDefault) + profiles.filter { !$0.isDefault }
        guard !query.isEmpty else { return ordered }
        return ordered.filter {
            let name = $0.bundleIdentifier.map { applicationName($0) ?? $0 } ?? allAppsName
            return name.localizedStandardContains(query) || ($0.bundleIdentifier?.localizedStandardContains(query) ?? false)
        }
    }
}
