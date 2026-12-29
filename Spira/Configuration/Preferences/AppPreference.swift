import Foundation

/// Values shared by storage and the private Settings transport.
enum PreferenceValue: Codable, Equatable {
    case boolean(Bool), number(Double), text(String)
}

enum PreferenceError: Error { case notEditable, invalidValue }

/// Sole owner of native preference keys, defaults and validation. No live IO.
enum AppPreference: String, CaseIterable, Codable {
    case appearance = "appAppearanceMode.v1"
    case language = "appLanguageMode.v1"
    case showFingerTouches = "showFingerTouches.v1"
    case showMenuBar = "showInMenuBar.v1"
    case showDock = "showInDock.v1"
    case threeFingerDragRelease = "threeFingerDragRelease.v1"
    case freezePointer = "freezePointer"
    case rotationSensitivity = "rotationSensitivity"
    case dialHandedness = "dialHandedness.v1"
    case ringAppearance = "ringAppearance.v1"
    case backgroundBlur = "backgroundBlurRadius.v1"
    case includeBetaUpdates = "updates.includeBeta.v1"
    case loginItemDefaultHandled = "loginItemDefaultHandled.v1"
    case onboardingStarted = "onboardingStarted.v1"
    case onboardingVersion = "onboardingCompletedVersion.v1"
    case hiddenGestureTemplates = "settings.hiddenGestureTemplates.v1"

    static let maximumBackgroundBlur = 1000.0
    var key: String { rawValue }
    var isSettingsEditable: Bool {
        return self != .includeBetaUpdates && self != .onboardingVersion && self != .onboardingStarted && self != .loginItemDefaultHandled
    }
    /// Stable public configuration names; storage keys stay private and unchanged.
    var controlName: String? {
        switch self {
        case .appearance: "appearance"
        case .language: "language"
        case .showFingerTouches: "showFingerTouches"
        case .showMenuBar: "showMenuBar"
        case .showDock: "showDock"
        case .threeFingerDragRelease: "threeFingerDragRelease"
        case .freezePointer: "freezePointer"
        case .rotationSensitivity: "rotationSensitivity"
        case .dialHandedness: "dialHandedness"
        case .ringAppearance: "ringAppearance"
        case .backgroundBlur: "backgroundBlur"
        case .hiddenGestureTemplates: "hiddenGestureTemplates"
        default: nil
        }
    }
    var defaultValue: PreferenceValue {
        switch self {
        case .appearance: .text(AppAppearanceMode.automatic.rawValue)
        case .language: .text(AppLanguageMode.automatic.rawValue)
        case .hiddenGestureTemplates: .text("[]")
        case .dialHandedness: .text(DialHandedness.right.rawValue)
        case .ringAppearance: .text(RingAppearance.balanced.rawValue)
        case .showFingerTouches, .showMenuBar, .freezePointer: .boolean(true)
        case .showDock, .includeBetaUpdates, .threeFingerDragRelease, .onboardingStarted, .loginItemDefaultHandled: .boolean(false)
        case .rotationSensitivity: .number(RotationSettings.defaultSensitivity)
        case .backgroundBlur: .number(8)
        case .onboardingVersion: .number(0)
        }
    }
    var defaultBool: Bool {
        guard case .boolean(let value) = defaultValue else { preconditionFailure("Not a Boolean preference") }
        return value
    }
    var defaultNumber: Double {
        guard case .number(let value) = defaultValue else { preconditionFailure("Not a number preference") }
        return value
    }
    var defaultText: String {
        guard case .text(let value) = defaultValue else { preconditionFailure("Not a text preference") }
        return value
    }
    func accepts(_ value: PreferenceValue) -> Bool {
        switch (defaultValue, value) {
        case (.boolean, .boolean): return true
        case (.number, .number(let number)):
            guard number.isFinite else { return false }
            switch self {
            case .rotationSensitivity: return (RotationSettings.minimumSensitivity...RotationSettings.maximumSensitivity).contains(number)
            case .backgroundBlur: return (0...Self.maximumBackgroundBlur).contains(number)
            case .onboardingVersion: return number >= 0 && number < Double(Int.max) && number.rounded() == number
            default: return false
            }
        case (.text, .text(let text)):
            switch self {
            case .appearance: return AppAppearanceMode(rawValue: text) != nil
            case .language: return AppLanguageMode(rawValue: text) != nil
            case .hiddenGestureTemplates:
                guard let data = text.data(using: .utf8), data.count <= 262144,
                      let ids = try? JSONDecoder().decode([String].self, from: data) else { return false }
                return ids.count <= 2048 && ids.allSatisfy { !$0.isEmpty && $0.utf8.count <= 1024 }
            case .dialHandedness: return DialHandedness(rawValue: text) != nil
            case .ringAppearance: return RingAppearance(rawValue: text) != nil
            default: return false
            }
        default: return false
        }
    }
    func normalized(_ value: PreferenceValue?) -> PreferenceValue {
        guard let value, accepts(value) else { return defaultValue }
        return value
    }
}
