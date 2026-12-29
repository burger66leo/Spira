import Foundation
import SpiraExtensionKit

/// Interaction-owned values are canonical in memory and on disk. No mutable index.
enum LocalActionStorage {
    static func actions(in profiles: [AppProfile]) -> [SpiraAction] {
        profiles.flatMap { profile in
            (profile.dial?.localActions ?? []) + GestureStartRegion.edges.flatMap { profile.edges[$0]?.settings?.localActions ?? [] }
        }
    }

    static func validate(_ profiles: [AppProfile]) throws {
        var claimed = Set<String>()
        func owner(_ references: [String], actions: [SpiraAction], aliases: Bool) throws {
            let ids = references.filter { !$0.isEmpty }
            let locals = actions.map(\.id)
            guard Set(locals).count == locals.count, !locals.contains(""),
                  Set(ids) == Set(locals), aliases || Set(ids).count == ids.count,
                  claimed.isDisjoint(with: locals) else { throw ownershipError() }
            claimed.formUnion(locals)
        }
        for profile in profiles {
            if let dial = profile.dial {
                try owner(dial.actionIDs, actions: dial.localActions, aliases: false)
            }
            for edge in GestureStartRegion.edges {
                guard let binding = profile.edges[edge]?.settings else { continue }
                guard binding.isEnabled else { throw ownershipError() }
                let owned = Set(binding.localActions.map(\.id))
                guard Set(binding.slotBindings?.map(\.actionID) ?? []).isSubset(of: owned) else { throw ownershipError() }
                do {
                    guard Set(binding.editingPolicy.actionRequirements.keys).isSubset(of: owned) else { throw ownershipError() }
                }
                try owner(binding.referencedActionIDs, actions: binding.localActions,
                          aliases: binding.hasAuthoringConstraints || binding.slotBindings?.isEmpty == false)
            }
        }
    }

    static func orderedForStorage(_ profiles: [AppProfile]) throws -> [AppProfile] {
        try validate(profiles)
        return try profiles.map { original in
            var profile = original
            profile.dialOverride = try profile.dialOverride.mapSettings { original in
                var dial = original; dial.localActions = try select(dial.actionIDs, from: original.localActions); return dial
            }
            for edge in GestureStartRegion.edges {
                profile.edges[edge] = try profile.edges[edge].map { try $0.mapSettings { original in
                    var binding = original
                    binding.localActions = try select(binding.referencedActionIDs, from: original.localActions)
                    return binding
                } }
            }
            return profile
        }
    }

    static func orderedForEquality(_ profiles: [AppProfile]) -> [AppProfile] {
        profiles.map { original in
            var profile = original
            profile.dialOverride = profile.dialOverride.mapSettings { original in
                var dial = original; dial.localActions.sort { $0.id < $1.id }; return dial
            }
            for edge in GestureStartRegion.edges {
                profile.edges[edge] = profile.edges[edge].map { $0.mapSettings { original in
                    var binding = original; binding.localActions.sort { $0.id < $1.id }; return binding
                } }
            }
            return profile
        }
    }

    static func select(_ references: [String], from actions: [SpiraAction]) throws -> [SpiraAction] {
        var selected = Set<String>()
        return try references.filter { !$0.isEmpty && selected.insert($0).inserted }.map { id in
            guard let action = actions.first(where: { $0.id == id }) else { throw ownershipError() }
            return action
        }
    }
    static func ownershipError() -> ExtensionDiagnostic {
        .init(code: "invalid_local_action_ownership", path: "profiles", message: "Each configured action must belong to exactly one Dial or gesture, with all references resolved locally.")
    }
    static func retiredTemplateError() -> ExtensionDiagnostic {
        .init(code: "unsupported_legacy_template", path: "profiles", message: "Legacy template references are not supported in this configuration version.")
    }
}
