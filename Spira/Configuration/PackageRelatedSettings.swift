import Foundation

/// Related stored owners, not a package dependency or an application history.
/// Both Settings and control readback use this snapshot-only projection.
struct PackageRelatedSetting: Codable, Equatable, Identifiable {
    enum Location: String, Codable { case top, left, right, bottom, dial
        var region: GestureStartRegion? { GestureStartRegion(rawValue: rawValue) }
    }
    let profileID: String
    let bundleIdentifier: String?
    let location: Location
    let storedEnabled: Bool
    let profileEnabled: Bool
    let recordedVersions: [String]
    var id: String { profileID + "/" + location.rawValue }
}

extension SpiraConfiguration {
    func relatedSettings(toPackageID packageID: String) -> [PackageRelatedSetting] {
        var result: [PackageRelatedSetting] = []
        for profile in profiles.sorted(by: { $0.id < $1.id }) {
            func append(_ location: PackageRelatedSetting.Location, origin: ContentOrigin?,
                        actions: [SpiraAction], referencedIDs: [String], enabled: Bool) {
                let referenced = Set(referencedIDs)
                let origins = [origin].compactMap { $0 } + actions.filter { referenced.contains($0.id) }.compactMap(\.origin)
                let versions = Set(origins.filter { $0.packageID == packageID }.map(\.packageVersion)).sorted()
                guard !versions.isEmpty else { return }
                result.append(.init(profileID: profile.id, bundleIdentifier: profile.bundleIdentifier,
                    location: location, storedEnabled: enabled, profileEnabled: profile.isEnabled,
                    recordedVersions: versions))
            }
            for region in GestureStartRegion.edges {
                guard let assignment = profile.edges[region], let binding = assignment.settings,
                      let location = PackageRelatedSetting.Location(rawValue: region.rawValue) else { continue }
                append(location, origin: binding.origin, actions: binding.localActions,
                    referencedIDs: binding.referencedActionIDs, enabled: !assignment.isDisabled)
            }
            // inherit and disabled(nil) have no local content; never invent an App copy.
            if let dial = profile.dial {
                append(.dial, origin: dial.origin, actions: dial.localActions,
                    referencedIDs: dial.actionIDs, enabled: profile.isDialEnabled)
            }
        }
        return result
    }
}
