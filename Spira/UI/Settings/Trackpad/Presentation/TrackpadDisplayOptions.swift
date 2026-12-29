import SwiftUI

struct TrackpadDisplayOptions: Equatable {
    var showControls = true
    var transparentBackground = false
    var showContacts = AppPreference.showFingerTouches.defaultBool
    // Normal pages emphasize the selection; Canvas can compare all activation regions.
    var showRegions = TrackpadRegionVisibility.defaultValue.showsUnselectedRegions
    var showStages = true
    var diagnosticSnapshot: TrackpadObservationSnapshot?
}
private struct TrackpadDisplayOptionsKey: EnvironmentKey {
    static let defaultValue = TrackpadDisplayOptions()
}
extension EnvironmentValues {
    var trackpadDisplayOptions: TrackpadDisplayOptions {
        get { self[TrackpadDisplayOptionsKey.self] }
        set { self[TrackpadDisplayOptionsKey.self] = newValue }
    }
}
