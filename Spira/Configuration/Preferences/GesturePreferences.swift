import Foundation

enum GesturePreferences {
    static func current(preferences: PreferenceStore = .init()) -> GestureConfiguration {
        GestureConfiguration(rotationSensitivity: preferences.number(.rotationSensitivity),
            dialHandedness: preferences.enumValue(.dialHandedness, as: DialHandedness.self))
    }
}
