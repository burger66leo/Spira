import Foundation
import SpiraExtensionKit

/// A configuration destination captured before opening the editor. App routing stays in Profile.
struct ActionPlacement: Codable, Equatable, Hashable {
    enum Slot: Codable, Equatable, Hashable {
        case dial(String?)
        case stage(Int, negative: Bool)
        case shuttle(ShuttleActionRole)
        case continuous
        case tap(String?)
        case template(String)
    }
    let profileID: String
    let region: GestureStartRegion?
    let slot: Slot

    var requiresShortcut: Bool { if case .shuttle = slot { return true }; return false }
    func accepts(_ action: SpiraAction) -> Bool {
        switch slot {
        case .dial: return ActionRegistry.descriptor(action.type).eligibleSurfaces.contains("dial")
        case .stage: return ActionRegistry.descriptor(action.type).eligibleSurfaces.contains("edgeStage")
        case .continuous: return ActionRegistry.descriptor(action.type).eligibleSurfaces.contains("edgeContinuous")
        case .shuttle: return ActionRegistry.descriptor(action.type).eligibleSurfaces.contains("edgeShuttle")
        case .tap, .template: return false
        }
    }
    var capability: ActionCapability {
        if case .continuous = slot { return .continuous }
        return .oneShot
    }
}

struct ActionComposition: Identifiable {
    let id = UUID()
    let placement: ActionPlacement
    let previous: SpiraConfiguration
    let action: SpiraAction?
    let locksProvider: Bool
    var preparedBinding: GestureBinding? = nil
    var seed: SpiraAction? = nil
    var packageOperation: PackageOperationSelection? = nil
}

struct PackageOperationSelection {
    let package: NativeContentPackage
    let operationID: String

}

extension SpiraConfiguration {
    func placedAction(_ placement: ActionPlacement) -> SpiraAction? {
        guard let profile = profiles.first(where: { $0.id == placement.profileID }) else { return nil }
        let id: String?
        if case .dial(let item) = placement.slot {
            id = item.flatMap { dialConfiguration(for: profile).actionIDs.contains($0) ? $0 : nil }
        } else {
            guard let binding = effectiveGestures(for: profile).first(where: { $0.startRegion == placement.region }) else { return nil }
            id = binding.actionID(at: placement.slot)
        }
        return actions.first { $0.id == id }
    }

    /// One transaction owns both the setting and its placement. No unassigned draft is published.
    func settingAction(_ draft: SpiraAction?, at placement: ActionPlacement, preparedBinding: GestureBinding? = nil, validating: Bool = true, allocateID: @escaping InteractionOwnership.AllocateID = { UUID().uuidString }) throws -> SpiraConfiguration {
        guard let index = profiles.firstIndex(where: { $0.id == placement.profileID }) else { throw ConfigurationOperationError.stalePreview }
        var draft = draft
        if let value = draft, let effective = try extractedAction(value.id) { draft?.scope = try value.scope.combined(with: effective.scope) }
        if let draft {
            guard draft.isConfigured, placement.accepts(draft) else { throw ConfigurationOperationError.invalidFormat }
        }
        guard !placement.requiresShortcut || draft != nil else { throw ConfigurationOperationError.invalidFormat }
        var next = self
        if case .dial(let item) = placement.slot {
            let effective = dialConfiguration(for: profiles[index])
            let position = item.flatMap { effective.actionIDs.firstIndex(of: $0) }
            guard item == nil || position != nil else { throw ConfigurationOperationError.stalePreview }
            guard position != nil || effective.actionIDs.count < 5 else { throw ConfigurationOperationError.invalidFormat }
            var dial = try next.materializeDial(profileID: placement.profileID, allocateID: allocateID)
            let replacedID = position.map { dial.actionIDs[$0] }
            if var action = draft {
                action.id = position.map { dial.actionIDs[$0] } ?? allocateID()
                action.templateSlot = nil
                dial.localActions.removeAll { $0.id == action.id }
                dial.localActions.append(action)
                if let position { dial.actionIDs[position] = action.id } else { dial.actionIDs.append(action.id) }
            } else if let position { dial.actionIDs.remove(at: position) }
            next.profiles[index].storeDial(InteractionOwnership.finish(dial))
            if let replacedID {
            }
        } else {
            guard let region = placement.region else { throw ConfigurationOperationError.stalePreview }
            var binding: GestureBinding
            if let preparedBinding { binding = preparedBinding }
            else { binding = try next.materializeEdge(profileID: placement.profileID, edge: region, allocateID: allocateID).binding }
            if case .template = placement.slot {
                guard draft?.type == .raycastCommand else { throw ConfigurationOperationError.invalidFormat }
            } else {
                guard InteractionEditingCapabilities.allowsActionComposition(placement.slot, in: binding) else { throw ConfigurationOperationError.invalidFormat }
            }
            var id = ""
            if var action = draft {
                if case .template = placement.slot, let existing = binding.actionID(at: placement.slot),
                   let old = binding.localActions.first(where: { $0.id == existing }) {
                    let aliases = binding.slotBindings?.filter { $0.actionID == existing }.count ?? 0
                    action.id = aliases > 1 ? allocateID() : old.id
                    action.templateSlot = old.templateSlot; action.templateSlot?.id = action.id
                } else { action.id = allocateID(); action.templateSlot = nil }
                id = action.id
                binding.localActions.removeAll { $0.id == id }; binding.localActions.append(action)
            }
            if preparedBinding != nil {
                if let zones = binding.triggerConfiguration.tapZones {
                    binding.triggerConfiguration.tapZones = zones.map { original in var zone = original; zone.actionID = id; return zone }
                } else { binding.triggerConfiguration.tapActionID = id }
            } else { try binding.setActionID(id, at: placement.slot) }
            next.profiles[index].storeGesture(InteractionOwnership.finish(binding))
        }
        if validating { try ConfigurationValidator.validate(next) }
        return next
    }
}

extension GestureBinding {
    func actionID(at slot: ActionPlacement.Slot) -> String? {
        switch slot {
        case .stage(let index, let negative):
            let ids = negative ? negativeActionIDs : positiveActionIDs
            return ids.indices.contains(index) ? ids[index] : nil
        case .shuttle(let role):
            guard case .shuttle(let control) = interaction.operation else { return nil }
            return role.actionID(in: control)
        case .continuous: return continuousActionID
        case .tap(let zone):
            if let zone { return triggerConfiguration.tapZones?.first { $0.id == zone }?.actionID }
            return triggerConfiguration.tapActionID
        case .template(let id): return slotBindings?.first { $0.id == id }?.actionID
        case .dial: return nil
        }
    }
    mutating func setActionID(_ id: String, at slot: ActionPlacement.Slot) throws {
        switch slot {
        case .stage(let index, let negative):
            guard allowsDirectActionEditing, case .staged(var stages) = interaction.operation,
                  stages.indices.contains(index) else { throw ConfigurationOperationError.stalePreview }
            if negative { stages[index].negativeActionID = id } else { stages[index].positiveActionID = id }
            self.interaction = interaction.replacingOperation(.staged(stages)).editableCopy
        case .shuttle(let role):
            guard allowsDirectActionEditing, case .shuttle(var control) = interaction.operation, !id.isEmpty else { throw ConfigurationOperationError.stalePreview }
            switch role {
            case .reverse: control.reverseActionID = id
            case .stop: control.stopActionID = id
            case .forward: control.forwardActionID = id
            }
            self.interaction = interaction.replacingOperation(.shuttle(control)).editableCopy
        case .continuous:
            guard allowsDirectActionEditing, case .continuous(var control) = interaction.operation else { throw ConfigurationOperationError.stalePreview }
            control.actionID = id.isEmpty ? nil : id
            self.interaction = interaction.replacingOperation(.continuous(control)).editableCopy
        case .tap(let zone):
            guard allowsDirectActionEditing, triggerConfiguration.activation == .tap else { throw ConfigurationOperationError.stalePreview }
            if let zone {
                guard let index = triggerConfiguration.tapZones?.firstIndex(where: { $0.id == zone }) else { throw ConfigurationOperationError.stalePreview }
                triggerConfiguration.tapZones?[index].actionID = id
            } else { triggerConfiguration.tapActionID = id }
        case .template(let slotID):
            guard let index = slotBindings?.firstIndex(where: { $0.id == slotID }),
                  let connection = slotBindings?[index] else { throw ConfigurationOperationError.stalePreview }
            var recipe = interaction
            if case .staged(var selection) = recipe.operation {
                for i in connection.negativeStages { selection[i].negativeActionID = id }
                for i in connection.positiveStages { selection[i].positiveActionID = id }
                recipe = recipe.replacingOperation(.staged(selection))
            }
            if connection.tapTarget == true { triggerConfiguration.tapActionID = id }
            for zone in connection.tapZoneIDs ?? [] {
                if let i = triggerConfiguration.tapZones?.firstIndex(where: { $0.id == zone }) { triggerConfiguration.tapZones?[i].actionID = id }
            }
            self.interaction = recipe.editableCopy
            slotBindings?[index].actionID = id
        case .dial: throw ConfigurationOperationError.stalePreview
        }
    }
}

/// Typed editor destinations; playback command roles are never interchangeable with scalar slots.
enum ShuttleActionRole: String, Codable, CaseIterable, Hashable {
    case reverse, stop, forward
    func actionID(in control: ShuttleControl) -> String {
        switch self { case .reverse: control.reverseActionID; case .stop: control.stopActionID; case .forward: control.forwardActionID }
    }
    var title: LocalizedStringResource {
        switch self { case .reverse: L10n.Settings.shuttleReverseRole; case .stop: L10n.Settings.shuttleStopRole; case .forward: L10n.Settings.shuttleForwardRole }
    }
}

/// Pure Profile/Dial candidate edits. Global rotation preferences are deliberately outside this boundary.
enum DialConfigurationMutation: Codable {
    struct Application: Codable {
        let name: String
        let bundleIdentifier: String
        init(name: String, bundleIdentifier: String) { self.name = name; self.bundleIdentifier = bundleIdentifier }
        private enum CodingKeys: String, CodingKey { case name, bundleIdentifier }
        init(from decoder: Decoder) throws {
            try checkNativeFields(decoder, ["name", "bundleIdentifier"])
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name)
            bundleIdentifier = try c.decode(String.self, forKey: .bundleIdentifier)
        }
    }

    case move(IndexSet, to: Int)
    case remove(String)
    case applications([Application])
    case raycast([String])
    case haptic(Bool)
    case restoreInheritance
    case reorder([String])

    func applying(to configuration: SpiraConfiguration, profileID: String, validating: Bool = true, allocateID: @escaping InteractionOwnership.AllocateID = { UUID().uuidString }) throws -> SpiraConfiguration {
        guard let index = configuration.profiles.firstIndex(where: { $0.id == profileID }) else {
            throw ConfigurationOperationError.stalePreview
        }
        var next = configuration
        let effective = configuration.dialConfiguration(for: configuration.profiles[index])
        if case .restoreInheritance = self {
            guard !configuration.profiles[index].isDefault else { return configuration }
            next.profiles[index].storeDial(nil)
            return next
        }
        // Resolve item positions against the observed IDs before materializing inheritance.
        var dial = try next.materializeDial(profileID: profileID, allocateID: allocateID)
        switch self {
        case .reorder(let order):
            guard order.count == effective.actionIDs.count, Set(order) == Set(effective.actionIDs), Set(order).count == order.count else { throw ConfigurationOperationError.invalidFormat }
            dial.actionIDs = try order.map { id in
                guard let position = effective.actionIDs.firstIndex(of: id) else { throw ConfigurationOperationError.stalePreview }
                return dial.actionIDs[position]
            }
        case .move(let source, let destination):
            guard source.allSatisfy({ dial.actionIDs.indices.contains($0) }), (0...dial.actionIDs.count).contains(destination) else { throw ConfigurationOperationError.invalidFormat }
            let original = dial.actionIDs, moved = source.map { dial.actionIDs[$0] }
            var remaining = original.enumerated().filter { !source.contains($0.offset) }.map(\.element)
            remaining.insert(contentsOf: moved, at: destination - source.filter { $0 < destination }.count)
            dial.actionIDs = remaining
        case .remove(let id):
            if let position = effective.actionIDs.firstIndex(of: id) { dial.actionIDs.remove(at: position) }
        case .applications(let applications):
            guard (1...5).contains(applications.count), Set(applications.map(\.bundleIdentifier)).count == applications.count,
                  applications.allSatisfy({ !$0.bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { throw ConfigurationOperationError.invalidFormat }
            let owned = configuration.profiles[index].dial?.localActions ?? []
            dial.localActions = applications.map { application in
                if let existing = owned.first(where: {
                    $0.configuration == .launchApplication(bundleIdentifier: application.bundleIdentifier) && $0.isEnabled && $0.isConfigured && $0.templateSlot == nil
                }) { return existing }
                return SpiraAction(id: allocateID(), name: application.name,
                    configuration: .launchApplication(bundleIdentifier: application.bundleIdentifier))
            }
            dial.actionIDs = dial.localActions.map(\.id)
        case .raycast(let ids):
            guard (1...5).contains(ids.count), Set(ids).count == ids.count,
                  ids.allSatisfy({ id in configuration.actions.contains { $0.id == id && $0.type == .raycastCommand && $0.isEnabled && $0.isConfigured } }) else { throw ConfigurationOperationError.invalidFormat }
            var reused = Set<String>()
            let owned = configuration.profiles[index].dial?.localActions ?? []
            dial.localActions = try ids.map { id in
                var copy = try configuration.extractedAction(id)!; copy.templateSlot = nil
                if let existing = owned.first(where: { candidate in
                    guard !reused.contains(candidate.id) else { return false }
                    var value = candidate; value.id = copy.id; return value == copy
                }) { reused.insert(existing.id); return existing }
                copy.id = allocateID(); return copy
            }
            dial.actionIDs = dial.localActions.map(\.id)
        case .haptic(let enabled): dial.hapticEnabled = enabled
        case .restoreInheritance: break
        }
        switch self {
        default: break
        }
        next.profiles[index].storeDial(InteractionOwnership.finish(dial))
        if validating { try ConfigurationValidator.validate(next) }
        return next
    }
}

/// Shared pure Profile operations for native Settings and the configuration control transaction planner.
enum ProfileConfigurationMutation {
    static func create(_ bundleIdentifier: String, id: String = UUID().uuidString, in config: SpiraConfiguration) throws -> SpiraConfiguration {
        guard bundleIdentifier.range(of: ActionRegistry.bundleIdentifierPattern, options: .regularExpression) != nil,
              !config.profiles.contains(where: { $0.bundleIdentifier == bundleIdentifier || $0.id == id }) else { throw ConfigurationStorageError.conflict }
        var next = config
        next.profiles.append(.init(id: id, bundleIdentifier: bundleIdentifier, isEnabled: true))
        return next
    }
    static func remove(_ id: String, in config: SpiraConfiguration) throws -> SpiraConfiguration {
        guard config.profiles.contains(where: { $0.id == id && !$0.isDefault }) else { throw ConfigurationStorageError.conflict }
        var next = config; next.profiles.removeAll { $0.id == id }; return next
    }
    static func enabled(_ flag: Bool, profileID: String, in config: SpiraConfiguration) throws -> SpiraConfiguration {
        guard let i = config.profiles.firstIndex(where: { $0.id == profileID }) else { throw ConfigurationStorageError.conflict }
        var next = config; next.profiles[i].isEnabled = flag; return next
    }
}
