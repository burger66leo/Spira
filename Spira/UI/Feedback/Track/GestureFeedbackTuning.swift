import Foundation

/// Presentation parameters only. Canvas can compare them without changing
/// gesture recognition, execution policy or persisted preferences.
struct GestureFeedbackTuning: Equatable {
    var stretch = 0.28
    var stageResponse = 0.30
    var stageDamping = 0.90
    static let standard = GestureFeedbackTuning()
}
