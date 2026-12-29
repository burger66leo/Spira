import Foundation
import SpiraExtensionKit

/// A read-only projection of the recipe. It never resolves live devices or executes actions.
struct TemplateOperationGuide {
    enum Mode { case stages, continuous, tap, shuttle }
    struct Entry: Identifiable {
        let id: Int
        let direction: GestureDirection?
        let ordinal: Int
        let lower: Double?
        let upper: Double?
        let actionID: String
        let action: SpiraAction?
    }
    let isDial: Bool
    let identity: String
    let axis: GestureAxis?
    let mode: Mode
    let entries: [Entry]
    let mapping: ExtensionValueMapping?
    let coverage: GestureTriggerConfiguration.Coverage
    init(definition: GestureSourceDefinition) {
        self.init(identity: definition.id, axis: definition.axis, interaction: definition.interaction,
                  actions: definition.actions, trigger: .init())
    }
    init(identity: String, axis: GestureAxis?, interaction: InteractionDefinition, actions: [SpiraAction], trigger: GestureTriggerConfiguration) {
        if case .rotary = interaction.operation { isDial = true } else { isDial = false }
        self.identity = identity; self.axis = axis; coverage = trigger.coverage
        var result: [Entry] = []
        func append(_ id: String, direction: GestureDirection? = nil, ordinal: Int = 0, lower: Double? = nil, upper: Double? = nil) {
            result.append(.init(id: result.count, direction: direction, ordinal: ordinal, lower: lower, upper: upper,
                                actionID: id, action: actions.first { $0.id == id }))
        }
        if trigger.activation == .tap {
            mode = .tap; mapping = nil
            if let zones = trigger.tapZones {
                for (index, zone) in zones.sorted(by: { $0.lower < $1.lower }).enumerated() {
                    append(zone.actionID, ordinal: index + 1, lower: zone.lower, upper: zone.upper)
                }
            } else { append(trigger.tapActionID ?? "", ordinal: 1) }
        } else {
            switch interaction.operation {
            case .rotary(let ids):
                mode = .stages; mapping = nil
                for (index, id) in ids.enumerated() { append(id, ordinal: index + 1) }
            case .staged(let selection):
                mode = .stages; mapping = nil
                for direction in (axis ?? .horizontal).screenDirections {
                    for (index, stage) in selection.enumerated() {
                        append(direction.isNegative ? stage.negativeActionID : stage.positiveActionID,
                               direction: direction, ordinal: index + 1)
                    }
                }
            case .shuttle(let control):
                mode = .shuttle; mapping = nil
                let directions = (axis ?? .horizontal).screenDirections
                append(control.reverseActionID, direction: directions.first { $0.isNegative })
                append(control.stopActionID)
                append(control.forwardActionID, direction: directions.first { !$0.isNegative })
            case .continuous(let control):
                mode = .continuous; mapping = control.valueMapping
                for direction in (axis ?? .horizontal).screenDirections { append(control.actionID ?? "", direction: direction) }
            }
        }
        entries = result
    }
    var supportedRegions: [GestureStartRegion] { isDial ? [.center] : GestureStartRegion.edges.filter { axis == nil || $0.requiredAxis == axis } }
}
