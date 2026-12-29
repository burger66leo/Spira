#if DEBUG
import Foundation

/// Inert demo input uses the same Dial session and snapshot adapter as production.
@MainActor enum CommandRingPreviewFixtures {
    static func presentation(travel: Double = 0, debugMode: Bool = false) -> RingPresentation {
        let session = RingSession(dial: SpiraConfiguration.demo.resolvedDial(for: nil))
        let rotation = -(RotationSettings.activationRadians + travel * RotationSettings.referenceTravelRadians)
        session.select(progress: rotation)
        return RingPresentation(snapshot: session.snapshot, debugMode: debugMode)
    }
    static func model() -> CommandRingModel {
        let model = CommandRingModel()
        model.presentation = presentation()
        return model
    }
}
#endif
