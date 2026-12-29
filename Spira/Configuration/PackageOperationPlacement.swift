import Foundation

extension PackageOperationSelection {
    var action: SpiraAction { package.operations.first { $0.id == operationID }!.action }
    /// A finite list of current native slots; authored interactions retain their editing policy.
    func placements(in configuration: SpiraConfiguration, profileID: String) -> [ActionPlacement] {
        guard let profile = configuration.profiles.first(where: { $0.id == profileID }) else { return [] }
        guard action.scope.allows(destination: profile.bundleIdentifier) else { return [] }
        var result: [ActionPlacement] = []
        let dial = configuration.dialConfiguration(for: profile)
        if action.capability == .oneShot {
            if dial.actionIDs.count < 5 { result.append(.init(profileID: profileID, region: nil, slot: .dial(nil))) }
            result += dial.actionIDs.map { .init(profileID: profileID, region: nil, slot: .dial($0)) }
        }
        for binding in configuration.effectiveGestures(for: profile) {
            var slots: [ActionPlacement.Slot] = (binding.slotBindings ?? []).map { .template($0.id) }
            switch binding.interaction.operation {
            case .staged(let stages): slots += stages.indices.flatMap { [.stage($0, negative: true), .stage($0, negative: false)] }
            case .continuous: slots.append(.continuous)
            case .shuttle: slots += ShuttleActionRole.allCases.map { .shuttle($0) }
            case .rotary: break
            }
            if binding.triggerConfiguration.activation == .tap {
                if let zones = binding.triggerConfiguration.tapZones { slots += zones.map { .tap($0.id) } }
                else { slots.append(.tap(nil)) }
            }
            result += slots.compactMap { slot in
                let placement = ActionPlacement(profileID: profileID, region: binding.startRegion, slot: slot)
                guard placement.accepts(action), InteractionEditingCapabilities.allowsActionComposition(slot, in: binding) else { return nil }
                if case .template = slot, action.type != .raycastCommand { return nil }
                return placement
            }
        }
        return result
    }
}
