import SwiftUI

/// Presentation only receives resolved images. The default is a deterministic placeholder.
struct SettingsAppIcons {
    var name: (String) -> String? = { _ in nil }
    func displayName(for profile: AppProfile) -> String {
        guard let id = profile.bundleIdentifier else { return String(localized: L10n.Settings.globalProfile) }
        return name(id) ?? id
    }
    var resolve: (String) -> Image? = { _ in nil }
}
private struct SettingsAppIconsKey: EnvironmentKey {
    static let defaultValue = SettingsAppIcons()
}
extension EnvironmentValues {
    var settingsAppIcons: SettingsAppIcons {
        get { self[SettingsAppIconsKey.self] }
        set { self[SettingsAppIconsKey.self] = newValue }
    }
}
