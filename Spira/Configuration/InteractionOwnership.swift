import Foundation
import SpiraExtensionKit

extension InteractionOwnership {
    private static func ownershipError() -> ExtensionDiagnostic { LocalActionStorage.ownershipError() }
    static func copy(_ original: GestureBinding, allocateID: AllocateID = { UUID().uuidString }) throws -> (GestureBinding, [String: String]) {
        let owned = Set(original.localActions.map(\.id))
        guard owned == Set(original.referencedActionIDs.filter { !$0.isEmpty }),
              Set(original.slotBindings?.map(\.actionID) ?? []).isSubset(of: owned) else { throw ownershipError() }
        do {
            guard Set(original.editingPolicy.actionRequirements.keys).isSubset(of: owned) else { throw ownershipError() }
        }
        let mapping = try identities(original.localActions.map(\.id), allocateID: allocateID)
        var copy = original
        copy.remapActions(mapping)
        try independentPositions(&copy, allocateID: allocateID)
        return (copy, mapping)
    }
    static func copy(_ original: DialConfiguration, allocateID: AllocateID = { UUID().uuidString }) throws -> (DialConfiguration, [String: String]) {
        let mapping = try identities(original.localActions.map(\.id), allocateID: allocateID)
        var copy = original
        copy.actionIDs = original.actionIDs.map { mapping[$0] ?? $0 }
        copy.localActions = original.localActions.map { original in
            var action = original; action.id = mapping[original.id] ?? original.id
            action.templateSlot?.id = action.id; return action
        }
        return (copy, mapping)
    }
    private static func identities(_ ids: [String], allocateID: AllocateID) throws -> [String: String] {
        guard Set(ids).count == ids.count else { throw ownershipError() }
        var mapping: [String: String] = [:], allocated = Set(ids)
        for id in ids {
            let next = allocateID()
            guard !next.isEmpty, allocated.insert(next).inserted else { throw ownershipError() }
            mapping[id] = next
        }
        return mapping
    }

    static func finish(_ original: GestureBinding) -> GestureBinding {
        var binding = original
        let references = Set(binding.referencedActionIDs)
        binding.localActions.removeAll { !references.contains($0.id) }
        return binding
    }
    static func finish(_ original: DialConfiguration) -> DialConfiguration {
        var dial = original
        let references = Set(dial.actionIDs)
        dial.localActions.removeAll { !references.contains($0.id) }
        return dial
    }

    /// Free positions own separate values. Authored aliases remain local aliases.
    static func independentPositions(_ binding: inout GestureBinding,
                                     allocateID: AllocateID = { UUID().uuidString }) throws {
        guard !binding.hasAuthoringConstraints, binding.slotBindings?.isEmpty != false else { return }
        var seen = Set<String>(), allocated = Set(binding.localActions.map(\.id))
        func position(_ id: String) throws -> String {
            guard !id.isEmpty, !seen.insert(id).inserted else { return id }
            guard var action = binding.localActions.first(where: { $0.id == id }) else { throw ownershipError() }
            action.id = allocateID(); action.templateSlot = nil
            guard !action.id.isEmpty, allocated.insert(action.id).inserted else { throw ownershipError() }
            binding.localActions.append(action)
            return action.id
        }
        var interaction = binding.interaction
        switch interaction.operation {
        case .staged(var stages):
            for i in stages.indices {
                stages[i].negativeActionID = try position(stages[i].negativeActionID)
                stages[i].positiveActionID = try position(stages[i].positiveActionID)
            }
            interaction.operation = .staged(stages)
        case .continuous(var control):
            if let id = control.actionID { control.actionID = try position(id) }
            interaction.operation = .continuous(control)
        case .shuttle(var shuttle):
            shuttle.reverseActionID = try position(shuttle.reverseActionID)
            shuttle.stopActionID = try position(shuttle.stopActionID)
            shuttle.forwardActionID = try position(shuttle.forwardActionID)
            interaction.operation = .shuttle(shuttle)
        case .rotary: break
        }
        binding.interaction = interaction.editableCopy
        if let id = binding.triggerConfiguration.tapActionID { binding.triggerConfiguration.tapActionID = try position(id) }
        if let zones = binding.triggerConfiguration.tapZones {
            binding.triggerConfiguration.tapZones = try zones.map { original in
                var zone = original; zone.actionID = try position(zone.actionID); return zone
            }
        }
    }
}

extension SpiraConfiguration {
    /// Detach the effective owner restriction when an operation leaves its gesture.
    func extractedAction(_ id: String) throws -> SpiraAction? {
        for profile in profiles {
            if let dial = profile.dial, var action = dial.localActions.first(where: { $0.id == id }) {
                action.scope = try action.scope.combined(with: dial.scope)
                return action
            }
            for binding in profile.gestureBindings {
                if var action = binding.localActions.first(where: { $0.id == id }) {
                    action.scope = try action.scope.combined(with: binding.scope)
                    return action
                }
            }
        }
        return nil
    }

    /// Materialize exactly one addressed owner. Reading never calls this operation.
    mutating func materializeEdge(profileID: String, edge: GestureStartRegion,
                                  allocateID: @escaping InteractionOwnership.AllocateID = { UUID().uuidString }) throws -> (binding: GestureBinding, mapping: [String: String]) {
        guard let index = profiles.firstIndex(where: { $0.id == profileID }),
              let effective = effectiveGestures(for: profiles[index]).first(where: { $0.startRegion == edge }) else { throw LocalActionStorage.ownershipError() }
        if profiles[index].edges[edge]?.settings != nil { return (effective, [:]) }
        var reserved = Set(actions.map(\.id))
        var (copy, mapping) = try InteractionOwnership.copy(effective, allocateID: {
            let id = allocateID(); guard reserved.insert(id).inserted else { return "" }; return id
        })
        copy.isEnabled = effective.isEnabled
        profiles[index].storeGesture(copy)
        return (copy, mapping)
    }
    mutating func materializeDial(profileID: String,
                                  allocateID: @escaping InteractionOwnership.AllocateID = { UUID().uuidString }) throws -> DialConfiguration {
        guard let index = profiles.firstIndex(where: { $0.id == profileID }) else { throw LocalActionStorage.ownershipError() }
        if let owned = profiles[index].dial { return owned }
        var reserved = Set(actions.map(\.id))
        let (copy, _) = try InteractionOwnership.copy(dialConfiguration(for: profiles[index]), allocateID: {
            let id = allocateID(); guard reserved.insert(id).inserted else { return "" }; return id
        })
        profiles[index].storeDial(copy)
        return copy
    }
    /// Explicit detached author/fixture construction, never a decoder or mutation repair.
    static func materializing(actions: [SpiraAction], profiles originals: [AppProfile], savedActionPresets: [SavedActionPreset] = [],
                              deterministic: Bool = false, allocateID: @escaping InteractionOwnership.AllocateID = { UUID().uuidString }) throws -> Self {
        var claimed = Set<String>()
        let profiles = try originals.map { original in
            var profile = original
            func mapping(_ ids: [String], part: String) throws -> [String: String] {
                var result: [String: String] = [:]
                for id in Set(ids).sorted() where !id.isEmpty {
                    if claimed.insert(id).inserted { continue }
                    let fresh = deterministic ? "\(profile.id).\(part).\(id)" : allocateID()
                    guard !fresh.isEmpty, claimed.insert(fresh).inserted else { throw LocalActionStorage.ownershipError() }
                    result[id] = fresh
                }
                return result
            }
            profile.dialOverride = try profile.dialOverride.mapSettings { original in
                var dial = original
                dial.localActions = original.actionIDs.flatMap { id in actions.filter { $0.id == id } }
                let map = try mapping(dial.actionIDs, part: "dial")
                dial.actionIDs = dial.actionIDs.map { map[$0] ?? $0 }
                dial.localActions = dial.localActions.map { original in var action = original; action.id = map[action.id] ?? action.id; action.templateSlot?.id = action.id; return action }
                return dial
            }
            for edge in GestureStartRegion.edges {
                profile.edges[edge] = try profile.edges[edge].map { try $0.mapSettings { original in
                    var binding = original
                    var selected = Set<String>()
                    binding.localActions = binding.referencedActionIDs.filter { !$0.isEmpty && selected.insert($0).inserted }.flatMap { id in actions.filter { $0.id == id } }
                    binding.remapActions(try mapping(binding.referencedActionIDs, part: edge.rawValue))
                    binding.isEnabled = true
                    var occurrence = 0
                    try InteractionOwnership.independentPositions(&binding, allocateID: {
                        occurrence += 1
                        return deterministic ? "\(profile.id).\(edge.rawValue).position.\(occurrence)" : allocateID()
                    })
                    return binding
                } }
            }
            return profile
        }
        return .init(profiles: profiles, savedActionPresets: savedActionPresets)
    }
}
