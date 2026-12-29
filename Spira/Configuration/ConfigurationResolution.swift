import Foundation
import SpiraExtensionKit

/// Inspection identities are independent of whether an App has stored overrides.
enum ConfigurationInspectionTarget: Equatable {
    case global
    case application(String)
    case profile(String)
}
extension ConfigurationDestination {
    var inspectionTarget: ConfigurationInspectionTarget {
        bundleIdentifier.map(ConfigurationInspectionTarget.application) ?? .global
    }
}
enum ConfigurationResolutionMode {
    case inspect(target: ConfigurationInspectionTarget)
    case diagnostic(target: ConfigurationInspectionTarget, foreground: String?)
    case execute(foreground: String?)
}
enum ConfigurationOwnership: String, Codable { case global, app }
enum ConfigurationEditingKind: String, Codable {
    case templateLocked, editableCopy, manual
    static func kind(for binding: GestureBinding) -> Self {
        binding.hasAuthoringConstraints ? .templateLocked : binding.origin == nil ? .manual : .editableCopy
    }
}
enum RoutingEvaluation: Equatable {
    case notEvaluated
    case evaluated(profileID: String?, enabled: Bool, reason: String?)
}
struct ConfigurationResolvedEdge {
    let binding: GestureBinding
    let ownership: ConfigurationOwnership
    let mode: ProfileGestureMode
    let sourceProfileID: String
    var editingKind: ConfigurationEditingKind { .kind(for: binding) }
    let unavailableReason: String?
    let preview: ResolvedGesture?
    var configuredEnabled: Bool { binding.isEnabled }
}
struct ConfigurationResolution {
    let requestedTarget: ConfigurationInspectionTarget
    let requestedBundleIdentifier: String?
    let storedProfile: AppProfile?
    let profileActive: Bool
    let edges: [ConfigurationResolvedEdge]
    let dial: ResolvedDial
    let dialOwnership: ConfigurationOwnership
    let routing: RoutingEvaluation
    let executable: ResolvedInteractionProfile?
    var storedAppProfileID: String? { storedProfile.flatMap { $0.isDefault ? nil : $0.id } }
    var diagnosticPreview: TrackpadObservationConfiguration {
        .init(profileID: storedProfile?.id ?? "", gestures: edges.compactMap { $0.configuredEnabled ? $0.preview : nil }, dial: dial)
    }
}

/// All modes share effective values and availability. Only execute returns dispatchable content.
enum ConfigurationResolver {
    static func resolve(_ configuration: SpiraConfiguration, mode: ConfigurationResolutionMode) throws -> ConfigurationResolution {
        let target: ConfigurationInspectionTarget
        let foreground: String?
        let execution: Bool
        switch mode {
        case .inspect(let requested): target = requested; foreground = nil; execution = false
        case .diagnostic(let requested, let app): target = requested; foreground = app; execution = false
        case .execute(let app):
            guard let selected = routedProfile(in: configuration, foreground: app) else {
                return .init(requestedTarget: app.map(ConfigurationInspectionTarget.application) ?? .global,
                    requestedBundleIdentifier: app, storedProfile: nil, profileActive: false, edges: [],
                    dial: .init(configuration: .init(actionIDs: []), actions: [], isEnabled: false), dialOwnership: .global,
                    routing: .evaluated(profileID: nil, enabled: false, reason: "no_active_profile"), executable: nil)
            }
            target = .profile(selected.id); foreground = app; execution = true
        }
        guard let global = configuration.profiles.first(where: \.isDefault) else { throw ConfigurationOperationError.invalidFormat }
        let stored: AppProfile?
        let bundle: String?
        switch target {
        case .global: stored = global; bundle = nil
        case .profile(let id):
            guard let profile = configuration.profiles.first(where: { $0.id == id }) else {
                throw ConfigurationControlDiagnostic(code: "profile_not_found", path: "/profileID", message: "Profile ID does not exist.")
            }
            stored = profile; bundle = profile.bundleIdentifier
        case .application(let identifier):
            let matches = configuration.profiles.filter { !$0.isDefault && $0.bundleIdentifier == identifier }
            guard matches.count <= 1 else { throw ConfigurationOperationError.invalidFormat }
            stored = matches.first; bundle = identifier
        }
        let isGlobal = stored?.isDefault == true
        let edges = GestureStartRegion.edges.compactMap { edge -> ConfigurationResolvedEdge? in
            let assignment = stored?.edges[edge] ?? .inherit
            guard var binding = assignment.settings ?? global.edges[edge]?.settings else { return nil }
            let inherited = assignment.settings == nil
            binding.isEnabled = !assignment.isDisabled && (!inherited || global.edges[edge]?.isDisabled != true)
            let reason = availability(binding, configuration: configuration)
            return .init(binding: binding, ownership: isGlobal || assignment == .inherit ? .global : .app,
                mode: stored?.gestureMode(for: edge) ?? .inherit,
                sourceProfileID: inherited ? global.id : stored?.id ?? global.id, unavailableReason: reason,
                preview: reason == nil ? ResolvedGesture(binding: binding, actions: binding.localActions) : nil)
        }
        let assignment = stored?.dialOverride ?? .inherit
        let dial = assignment.settings ?? global.dial ?? .init(actionIDs: [])
        let dialEnabled = !assignment.isDisabled && (assignment.settings != nil || global.isDialEnabled)
        let effectiveDialActions = try InteractionOwnership.effectiveActions(dial.localActions, scope: dial.scope)
        let resolvedDial = ResolvedDial(configuration: dial, actions: dial.actionIDs.compactMap { id in
            effectiveDialActions.first { $0.id == id && $0.isEnabled && $0.isConfigured && $0.capability == .oneShot }
        }, isEnabled: dialEnabled)
        let active = stored?.isEnabled ?? true
        let routing: RoutingEvaluation
        let executable: ResolvedInteractionProfile?
        if execution, let stored {
            let gestures = edges.compactMap { edge -> ResolvedGesture? in
                guard edge.configuredEnabled, let preview = edge.preview else { return nil }
                if let required = edge.binding.interaction.behaviorContract().requiredForegroundBundleIdentifier, foreground != required { return nil }
                return preview
            }
            executable = .init(context: configuration.profileContext(stored), gestures: gestures, dial: resolvedDial)
            routing = .evaluated(profileID: stored.id, enabled: true, reason: nil)
        } else {
            executable = nil
            if let foreground {
                let routed = try resolve(configuration, mode: .execute(foreground: foreground))
                routing = routed.routing
            } else { routing = .notEvaluated }
        }
        return .init(requestedTarget: target, requestedBundleIdentifier: bundle, storedProfile: stored, profileActive: active,
            edges: edges, dial: resolvedDial, dialOwnership: isGlobal || assignment == .inherit ? .global : .app,
            routing: routing, executable: executable)
    }

    /// Ambiguous unvalidated App matches fail closed; inactive Apps continue to Global.
    static func routedProfile(in configuration: SpiraConfiguration, foreground: String?) -> AppProfile? {
        let matches = configuration.profiles.filter { !$0.isDefault && $0.isEnabled && $0.bundleIdentifier == foreground && foreground != nil }
        guard matches.count <= 1 else { return nil }
        return matches.first ?? configuration.profiles.first { $0.isDefault && $0.isEnabled }
    }

    private static func availability(_ binding: GestureBinding, configuration: SpiraConfiguration) -> String? {
        if configuration.hasUnconfiguredRequiredSlots(binding) { return "required_slot_unconfigured" }
        guard binding.triggerConfiguration == .init() else { return "unsupported_trigger" }
        let ids = binding.referencedActionIDs.filter { !$0.isEmpty }
        guard !ids.isEmpty else { return "unavailable_behavior" }
        let operation = binding.interaction.operation
        for id in ids {
            guard let action = binding.localActions.first(where: { $0.id == id }), action.isEnabled, action.isConfigured else { return "action_unavailable" }
            if case .staged = operation {
                guard action.capability == .oneShot else { return "incompatible_action" }; continue
            }
            switch (operation, action.configuration) {
            case (.continuous, .volume), (.shuttle, .keyboardShortcut): break
            default: return "incompatible_action"
            }
        }
        return ResolvedGesture(binding: binding, actions: binding.localActions) == nil ? "unavailable_behavior" : nil
    }
}

extension ConfigurationResolver {
    /// App-wide native rotation policy uses exactly the executable Dial resolution rules.
    static func nativeRotationEligibility(_ configuration: SpiraConfiguration) -> NativeRotationEligibility {
        func usable(_ bundle: String?) -> Bool {
            guard let profile = try? resolve(configuration, mode: .execute(foreground: bundle)).executable else { return false }
            return profile.dial.isEnabled && !profile.dial.actions.isEmpty
        }
        var value = NativeRotationEligibility(global: usable(nil))
        for profile in configuration.profiles where !profile.isDefault {
            if let bundle = profile.bundleIdentifier { value.applications[bundle] = usable(bundle) }
        }
        return value
    }
}
