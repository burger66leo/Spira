import Foundation

/// App composition supplies system access; Canvas supplies inert snapshots and commands.
struct OnboardingDependencies {
    var touchTransport = TrackpadObservationTransport.unavailable
    var verificationConfiguration: () -> TrackpadObservationConfiguration = {
        .init(profileID: AppProfile.defaultID, gestures: [], dial: .init(configuration: .init(actionIDs: []), actions: [], isEnabled: false))
    }
}
