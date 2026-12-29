import Foundation

enum GestureState: Equatable {
    case idle, tracking, rejected
    case active(progress: Double)
}

/// Geometry evidence only; selection, freezing policy and haptics belong to Interaction.
enum GestureEvent: Equatable {
    case candidateReady(Bool)
    case activated(progress: Double)
    case changed(progress: Double)
    case ended
    case cancelled(GestureCancellationReason)
}
