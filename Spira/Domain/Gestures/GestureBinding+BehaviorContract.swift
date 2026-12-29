import SpiraExtensionKit

extension ResolvedGestureBinding {
    var behaviorContract: GestureBehaviorContract {
        resolved.definition.behaviorContract(trigger: source.triggerConfiguration)
    }
    var isScalarInteraction: Bool { behaviorContract.requiresValueSession }
    var usesStageLayout: Bool { behaviorContract.usesStageLayout }
}
