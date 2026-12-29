import Foundation

extension ConfigurationIssue {
    var resource: LocalizedStringResource {
        switch self {
        case .defaultProfileRequired: L10n.System.defaultProfileRequired
        case .dialRequired: L10n.System.dialRequired
        case .duplicateAction: L10n.System.duplicateAction
        case .duplicateProfile: L10n.System.duplicateProfile
        case .duplicateApplicationProfile: L10n.System.duplicateApplicationProfile
        case .invalidProfileApplication: L10n.System.invalidProfileApplication
        case .profileIDRequired: L10n.System.profileIDRequired
        case .actionIDRequired: L10n.System.actionIDRequired
        case .invalidActionPreset: L10n.Settings.invalidActionPreset
        case .templateUnsupported: L10n.Settings.templateUnsupported
        case .centerHold: L10n.System.centerHold
        case .gestureOverlap(let v0, let v1, let v2): L10n.System.gestureOverlap(v0.displayName, v1.displayName, v2.displayName)
        case .invalidDial(let v0): L10n.System.invalidDial(v0.displayName)
        case .invalidEdgeSlots(let profile): L10n.System.invalidEdgeSlots(profile.displayName)
        case .duplicateGesture(let v0): L10n.System.duplicateGesture(v0.displayName)
        case .overlappingGestures(let v0): L10n.System.overlappingGestures(v0.displayName)
        case .invalidGeometry(let v0): L10n.System.invalidGeometry(v0.displayName)
        case .invalidSensitivity(let v0): L10n.System.invalidSensitivity(v0.displayName)
        case .invalidGestureAction(let v0, let v1): L10n.System.invalidGestureAction(v0, v1.displayName)
        case .invalidDetents(let v0): L10n.System.invalidDetents(v0.displayName)
        }
    }
}
