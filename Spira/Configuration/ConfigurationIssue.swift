import Foundation

/// App-owned error semantics; descriptions resolve only when presented.
enum ConfigurationIssue: Equatable {
    case defaultProfileRequired
    case dialRequired
    case duplicateAction
    case duplicateProfile
    case duplicateApplicationProfile
    case invalidProfileApplication
    case profileIDRequired
    case actionIDRequired
    case invalidActionPreset, templateUnsupported
    case centerHold
    case gestureOverlap(GestureBinding, GestureBinding, AppProfile)
    case invalidDial(AppProfile)
    case duplicateGesture(AppProfile)
    case invalidEdgeSlots(AppProfile)
    case overlappingGestures(AppProfile)
    case invalidGeometry(GestureBinding)
    case invalidSensitivity(GestureBinding)
    case invalidGestureAction(String, GestureBinding)
    case invalidDetents(GestureBinding)

}
