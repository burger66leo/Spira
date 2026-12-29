import SwiftUI

/// Values supplied by the live wrapper or by the memory-only Canvas owner.
struct DialPreferences {
    var handedness: Binding<String> = .constant(AppPreference.dialHandedness.defaultText)
    var rotationSensitivity: Binding<Double> = .constant(AppPreference.rotationSensitivity.defaultNumber)
    var freezePointer: Binding<Bool> = .constant(AppPreference.freezePointer.defaultBool)
    var ringAppearance: Binding<String> = .constant(AppPreference.ringAppearance.defaultText)
    var backgroundBlurRadius: Binding<Double> = .constant(AppPreference.backgroundBlur.defaultNumber)
}

private struct DialPreferencesKey: EnvironmentKey {
    static let defaultValue = DialPreferences()
}

extension EnvironmentValues {
    var dialPreferences: DialPreferences {
        get { self[DialPreferencesKey.self] }
        set { self[DialPreferencesKey.self] = newValue }
    }
}
