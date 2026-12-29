import Foundation
import SpiraExtensionKit

/// Immutable compiled snapshot shared by edge, scalar, live segmented and rotary sessions.
/// Factories pair input, behavior and execution so callers cannot assemble invalid combinations.
struct CompiledInteraction {
    enum Placement: Equatable { case edge(GestureStartRegion), dial }
    struct EdgeInput {
        let region: GestureStartRegion
        let axis: GestureAxis
        let fingerCount: Int
        let startRect: NormalizedRect
        let geometry: GestureTriggerGeometry
        let trigger: GestureTriggerConfiguration
        let armingSeconds: Double
    }
    struct RotationInput {
        let sensitivity: Double
        let handedness: DialHandedness
    }
    enum Input { case edgeContact(EdgeInput), rotation(RotationInput) }
    enum CommandLayout {
        case linearRegions(StagedSelection)
        case rotaryMenu(actionIDs: [String])
        /// Preserve the existing tap route without a dormant motion behavior taking precedence.
        case tapTargets(GestureTriggerConfiguration)
    }
    struct ValueAdjustment {
        let control: ContinuousControl
        let neutralDistance: Double
        let fullRangeDistance: Double
    }
    struct ShuttleMapping {
        let control: ShuttleControl
        let neutralDistance: Double
        let fullRangeDistance: Double
    }
    enum Behavior {
        case commandSelection(CommandLayout)
        case valueAdjustment(ValueAdjustment)
        case shuttle(ShuttleMapping)
    }
    enum Execution {
        case commands([SpiraAction])
        case value(action: SpiraAction?, mapping: ExtensionValueMapping?)
        case shuttle(ShuttleCommands?)
    }
    enum CompletionPolicy { case commandOnRelease, retainOrRestoreValue, stopForegroundPlayback }
    struct Feedback {
        let hapticEnabled: Bool
        /// nil retains the Dial's existing platform default.
        let freezePointer: Bool?
    }

    let definition: InteractionDefinition
    let placement: Placement
    let input: Input
    let behavior: Behavior
    let execution: Execution
    let feedback: Feedback
    let isEnabled: Bool
    let requiresNativeWindowCapture: Bool

    private init(definition: InteractionDefinition, placement: Placement, input: Input, behavior: Behavior, execution: Execution,
                 feedback: Feedback, isEnabled: Bool, requiresNativeWindowCapture: Bool) {
        self.definition = definition; self.placement = placement; self.input = input; self.behavior = behavior
        self.execution = execution; self.feedback = feedback; self.isEnabled = isEnabled
        self.requiresNativeWindowCapture = requiresNativeWindowCapture
    }

    var completionPolicy: CompletionPolicy {
        switch execution {
        case .commands: .commandOnRelease
        case .value: .retainOrRestoreValue
        case .shuttle: .stopForegroundPlayback
        }
    }
    var commandActions: [SpiraAction] {
        if case .commands(let actions) = execution { return actions }; return []
    }
    var valueAction: SpiraAction? {
        if case .value(let action, _) = execution { return action }; return nil
    }
    var valueMapping: ExtensionValueMapping? {
        if case .value(_, let mapping) = execution { return mapping }; return nil
    }
    var shuttleCommands: ShuttleCommands? {
        if case .shuttle(let commands) = execution { return commands }; return nil
    }

    static func edge(source: GestureBinding, interaction: InteractionDefinition, actions: [SpiraAction]) -> Self {
        func action(_ id: String?) -> SpiraAction? {
            actions.first { $0.id == id && $0.isEnabled && $0.isConfigured }
        }
        let behavior: Behavior
        let execution: Execution
        let motionIDs: [String]
        switch interaction.operation {
        case .rotary(let ids):
            behavior = .commandSelection(.rotaryMenu(actionIDs: ids))
            motionIDs = ids; execution = .commands(ids.compactMap(action))
        case .staged(let selection):
            behavior = .commandSelection(.linearRegions(selection))
            motionIDs = selection.flatMap { [$0.negativeActionID, $0.positiveActionID] }
            execution = .commands(motionIDs.compactMap(action))
        case .continuous(let control):
            behavior = .valueAdjustment(.init(control: control, neutralDistance: source.neutralDistance, fullRangeDistance: source.fullRangeDistance))
            motionIDs = control.actionID.map { [$0] } ?? []
            execution = .value(action: action(control.actionID), mapping: control.valueMapping)
        case .shuttle(let control):
            behavior = .shuttle(.init(control: control, neutralDistance: source.neutralDistance, fullRangeDistance: source.fullRangeDistance)); motionIDs = control.actionIDs
            let commands: ShuttleCommands?
            if let reverse = action(control.reverseActionID), case .keyboardShortcut = reverse.configuration,
               let stop = action(control.stopActionID), case .keyboardShortcut = stop.configuration,
               let forward = action(control.forwardActionID), case .keyboardShortcut = forward.configuration {
                commands = .init(reverse: reverse, stop: stop, forward: forward)
            } else { commands = nil }
            execution = .shuttle(commands)
        }
        let tap = source.triggerConfiguration.activation == .tap
        // Keep the established capture eligibility of dormant recipe references on tap bindings.
        let capture: Bool
        if case .value = execution, !tap { capture = false }
        else { capture = (motionIDs + source.triggerActionIDs).compactMap(action).contains { $0.configuration.nativeWindowRequest != nil } }
        return .init(definition: interaction, placement: .edge(source.startRegion),
            input: .edgeContact(.init(region: source.startRegion, axis: source.axis, fingerCount: source.fingerCount,
                startRect: source.startRect, geometry: source.resolvedTrigger, trigger: source.triggerConfiguration, armingSeconds: source.armingSeconds)),
            behavior: tap ? .commandSelection(.tapTargets(source.triggerConfiguration)) : behavior,
            execution: tap ? .commands(source.triggerActionIDs.compactMap(action)) : execution,
            feedback: .init(hapticEnabled: source.hapticEnabled, freezePointer: source.freezePointer),
            isEnabled: source.isEnabled, requiresNativeWindowCapture: capture)
    }

    static func rotation(dial: ResolvedDial, configuration: GestureConfiguration) -> Self {
        let actions = Array(dial.actions.prefix(5))
        return .init(definition: dial.configuration.definition, placement: .dial,
            input: .rotation(.init(sensitivity: configuration.rotationSensitivity, handedness: configuration.dialHandedness)),
            behavior: .commandSelection(.rotaryMenu(actionIDs: actions.map(\.id))),
            execution: .commands(actions),
            feedback: .init(hapticEnabled: dial.configuration.hapticEnabled, freezePointer: nil),
            isEnabled: dial.isEnabled,
            requiresNativeWindowCapture: dial.actions.contains { $0.configuration.nativeWindowRequest != nil })
    }
}
