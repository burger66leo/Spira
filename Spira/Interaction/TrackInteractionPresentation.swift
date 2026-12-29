import Foundation

struct TrackStagePresentation: Identifiable {
    let id: Int
    let position: Double
    var action: SpiraAction? = nil
}

/// Runtime feedback uses the same selected stage and axis as execution.
struct TrackInteractionPresentation {
    let axis: GestureAxis
    let region: GestureStartRegion
    let action: SpiraAction?
    let position: Double
    let selectedStage: Int
    let stages: [TrackStagePresentation]
    var neutralPosition = 0.5
    var isTap = false
    var requestedStage: Int? = nil
}

/// Presentation consumes a response already adjusted by the binding's speed.
enum TrackFeedbackMotion {
    private static let continuousVisualGain = 0.85

    static func continuousPosition(normalizedDelta: Double) -> Double {
        // Slightly soften visual travel so the cap reaches the ends later.
        // Execution keeps its original units and the rail keeps its full reach.
        min(1, max(0, 0.5 + ContinuousControlTuning.rangeFraction(normalizedDelta: normalizedDelta) * continuousVisualGain))
    }
}
