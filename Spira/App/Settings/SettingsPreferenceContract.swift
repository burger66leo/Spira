import Foundation
import ServiceManagement

/// Private transport allowlist; definitions and persistence belong to Configuration.
enum SettingsPreferenceContract {
    static func applyLoginItemDefault(preferences: PreferenceStore, createdConfiguration: Bool,
                                      status: @autoclosure () -> SettingsLoginItemStatus,
                                      register: () throws -> Void) throws {
        guard !preferences.bool(.loginItemDefaultHandled) else { return }
        // Consume the default before registration. Later changes belong to the user, including in System Settings.
        try preferences.write(.boolean(true), for: .loginItemDefaultHandled)
        guard createdConfiguration, !preferences.bool(.onboardingStarted), preferences.onboardingVersion == nil,
              status() == .disabled else { return }
        try register()
    }

    static func snapshot(_ defaults: UserDefaults = PreferenceStore.liveDefaults) -> [String: PreferenceValue] {
        let store = PreferenceStore(defaults: defaults)
        return Dictionary(uniqueKeysWithValues: AppPreference.allCases.filter(\.isSettingsEditable).map {
            ($0.key, store.value($0))
        })
    }
    static func write(_ value: PreferenceValue, key: String, store defaults: UserDefaults = PreferenceStore.liveDefaults) throws {
        guard let preference = AppPreference(rawValue: key), preference.isSettingsEditable else { throw PreferenceError.notEditable }
        try PreferenceStore(defaults: defaults).write(value, for: preference)
    }
}

extension SettingsLoginItemStatus {
    init(mainAppStatus: SMAppService.Status?) {
        guard let mainAppStatus else { self = .unavailable; return }
        switch mainAppStatus {
        // macOS can report a missing main-app record before the first registration.
        case .notRegistered, .notFound: self = .disabled
        case .enabled: self = .enabled
        case .requiresApproval: self = .requiresApproval
        @unknown default: self = .unavailable
        }
    }
}
