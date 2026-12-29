import Foundation

enum TrackpadObservationPhase: String, Codable, Equatable { case idle, waiting, recognizing, active, cancelled, committed }

struct TrackpadObservationSnapshot: Codable, Equatable {
    var phase: TrackpadObservationPhase = .idle
    var cancellationReason: GestureCancellationReason?
    var fingers: [Finger] = []
    /// Independent of whether contact markers are hidden by presentation.
    var hasLiveContact: Bool?
    var binding: GestureBinding?
    var start: CGPoint?
    var current: CGPoint?
    var armingProgress = 0.0
    var signedStage = 0
    var candidateActionID: String?
    /// Standard-travel execution units; divide by standardTravel for a range fraction.
    var continuousProgress: Double?
    /// Requested live-control segment, not an observed external application value.
    var requestedStage: Int?
    /// Only the captured shuttle keyboard command; never arbitrary script/URL payloads.
    var requestedAction: SpiraAction?
    var dialPhase: Double?
    var deviceID: UInt?
    var time = 0.0
    var profileID = ""
}

struct TrackpadObservationConfiguration {
    let profileID: String
    let gestures: [ResolvedGesture]
    let dial: ResolvedDial
}
