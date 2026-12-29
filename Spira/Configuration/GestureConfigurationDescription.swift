import Foundation
import SpiraExtensionKit

/// Read projections are shared by native editing and CLI rendering; they never mutate a Profile.
struct GestureConfigurationDescription: Codable {
    struct Target: Codable {
        var profileID: String?
        var bundleIdentifier: String?
        var displayName: String
        var edge: String?
    }
    struct Routed: Codable {
        var profileID: String?
        var evaluation: String
        var source: String
        var enabled: Bool
        var function: String?
    }
    var target: Target
    var source: ConfigurationOwnership
    var sourceProfileID: String
    var editingKind: ConfigurationEditingKind
    var overrideMode: String
    var configuredEnabled: Bool
    var effectiveEnabled: Bool
    var profileActive: Bool
    var suppressionReason: String?
    var routed: Routed
    var description: GestureControlDescription
    var contentOrigin: ContentOrigin?
    var inheritanceOrigin: ContentOrigin?
    var inheritanceFunction: GestureBehaviorContract.Route?

    static func make(profileID: String, edge: GestureStartRegion, configuration: SpiraConfiguration,
                     displayName: String? = nil) throws -> Self {
        try make(target: .profile(profileID), edge: edge, configuration: configuration, displayName: displayName)
    }

    static func make(target: ConfigurationInspectionTarget, edge: GestureStartRegion, configuration: SpiraConfiguration,
                     displayName: String? = nil) throws -> Self {
        let view = try ConfigurationResolver.resolve(configuration, mode: .inspect(target: target))
        guard let selected = view.edges.first(where: { $0.binding.startRegion == edge }) else { throw ConfigurationOperationError.stalePreview }
        let binding = selected.binding
        var details = GestureConfigurationService.describe(binding: binding, profileID: view.storedProfile?.id ?? AppProfile.defaultID,
            bundleIdentifier: view.requestedBundleIdentifier, profileMode: selected.mode, in: configuration)
        details.definitions.removeAll { $0.id == .regionCenter || $0.id == .isEnabled }
        let enabled = view.profileActive && selected.configuredEnabled && selected.unavailableReason == nil
        let routed: Routed
        if let bundle = view.requestedBundleIdentifier {
            let execution = try ConfigurationResolver.resolve(configuration, mode: .execute(foreground: bundle))
            let routedEdge = execution.edges.first { $0.binding.startRegion == edge }
            routed = .init(profileID: execution.storedProfile?.id, evaluation: "evaluated",
                source: routedEdge?.ownership.rawValue ?? "global",
                enabled: execution.executable?.gestures.contains { $0.binding.startRegion == edge } == true,
                function: routedEdge?.binding.behaviorContract.route.rawValue)
        } else {
            routed = .init(profileID: nil, evaluation: "notEvaluated", source: "global", enabled: false, function: nil)
        }
        let global = try ConfigurationResolver.resolve(configuration, mode: .inspect(target: .global)).edges.first { $0.binding.startRegion == edge }
        return .init(target: .init(profileID: view.storedProfile?.id, bundleIdentifier: view.requestedBundleIdentifier,
                displayName: displayName ?? view.requestedBundleIdentifier ?? "Global", edge: edge.rawValue),
            source: selected.ownership, sourceProfileID: selected.sourceProfileID, editingKind: selected.editingKind, overrideMode: selected.mode.rawValue,
            configuredEnabled: selected.configuredEnabled, effectiveEnabled: enabled, profileActive: view.profileActive,
            suppressionReason: enabled ? nil : !view.profileActive ? "profile_inactive" : !selected.configuredEnabled ? "disabled" : selected.unavailableReason,
            routed: routed, description: details, contentOrigin: binding.origin,
            inheritanceOrigin: global?.binding.authoredOrigin, inheritanceFunction: global?.binding.behaviorContract.route)
    }
}
