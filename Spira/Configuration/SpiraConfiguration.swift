import Foundation
import SpiraExtensionKit

struct SpiraConfiguration: Codable, Equatable {
    static let currentSchemaVersion = 10
    var schemaVersion = currentSchemaVersion
    /// Read-only traversal of canonical interaction-owned values.
    var actions: [SpiraAction] { LocalActionStorage.actions(in: profiles) }
    var profiles: [AppProfile]
    var sourceEntries: [PackageSourceEntry] = []
    var sourcePackages: [ExtensionPackage] { sourceEntries.map(\.package) }
    var savedActionPresets: [SavedActionPreset] = []

    init(profiles: [AppProfile], savedActionPresets: [SavedActionPreset] = []) {
        self.profiles = profiles; self.savedActionPresets = savedActionPresets
    }
    private enum CodingKeys: String, CodingKey { case schemaVersion, profiles, savedActionPresets, sourceEntries }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let version = try c.decode(Int.self, forKey: .schemaVersion)
        guard version == Self.currentSchemaVersion else { throw ConfigurationError.unsupportedVersion(version) }
        try checkNativeFields(decoder, ["schemaVersion", "profiles", "savedActionPresets", "sourceEntries"])
        let storedProfiles = try c.decode([AppProfile].self, forKey: .profiles)
        try LocalActionStorage.validate(storedProfiles)
        self.init(profiles: storedProfiles,
            savedActionPresets: try c.decodeIfPresent([SavedActionPreset].self, forKey: .savedActionPresets) ?? [])
        sourceEntries = try c.decode([PackageSourceEntry].self, forKey: .sourceEntries)
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(sourceEntries, forKey: .sourceEntries)
        try c.encode(LocalActionStorage.orderedForStorage(profiles), forKey: .profiles)
        try c.encode(savedActionPresets, forKey: .savedActionPresets)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.sourceEntries == rhs.sourceEntries && lhs.schemaVersion == rhs.schemaVersion && LocalActionStorage.orderedForEquality(lhs.profiles) == LocalActionStorage.orderedForEquality(rhs.profiles) && lhs.savedActionPresets == rhs.savedActionPresets
    }

    var defaultProfile: AppProfile { profiles.first { $0.isDefault }! }
    func action(_ id: String) -> SpiraAction? { actions.first { $0.id == id && $0.isEnabled && $0.isConfigured } }
    func profile(for bundleIdentifier: String?) -> AppProfile? {
        try? ConfigurationResolver.resolve(self, mode: .execute(foreground: bundleIdentifier)).storedProfile
    }
    func profileContext(_ profile: AppProfile) -> ProfileApplicationContext {
        .init(profileID: profile.id, bundleIdentifier: profile.bundleIdentifier,
              overriddenApplications: profile.isDefault ? profiles.filter { !$0.isDefault && $0.isEnabled }.compactMap(\.bundleIdentifier) : [])
    }
    func resolvedProfile(for application: String?) -> ResolvedInteractionProfile? {
        try? ConfigurationResolver.resolve(self, mode: .execute(foreground: application)).executable
    }
    func resolvedGestures(in profile: AppProfile) -> [ResolvedGesture] {
        (try? ConfigurationResolver.resolve(self, mode: .diagnostic(target: .profile(profile.id), foreground: nil)).diagnosticPreview.gestures) ?? []
    }
    func observationConfiguration(for profile: AppProfile) -> TrackpadObservationConfiguration {
        (try? ConfigurationResolver.resolve(self, mode: .diagnostic(target: .profile(profile.id), foreground: nil)).diagnosticPreview)
            ?? .init(profileID: profile.id, gestures: [], dial: .init(configuration: .init(actionIDs: []), actions: [], isEnabled: false))
    }
    func dialConfiguration(for profile: AppProfile) -> DialConfiguration {
        (try? ConfigurationResolver.resolve(self, mode: .inspect(target: .profile(profile.id))).dial.configuration) ?? .init(actionIDs: [])
    }
    func resolvedDial(for application: String?) -> ResolvedDial {
        resolvedProfile(for: application)?.dial ?? .init(configuration: .init(actionIDs: []), actions: [], isEnabled: false)
    }
    func dialPreview(for profile: AppProfile) -> ResolvedDial {
        (try? ConfigurationResolver.resolve(self, mode: .inspect(target: .profile(profile.id))).dial)
            ?? .init(configuration: .init(actionIDs: []), actions: [], isEnabled: false)
    }
    func gesture(_ id: String, for application: String?) -> ResolvedGesture? {
        resolvedGestures(for: application).first { $0.binding.id == id }
    }
    func resolvedGestures(for application: String?) -> [ResolvedGesture] {
        resolvedProfile(for: application)?.gestures ?? []
    }

    func hasUnconfiguredRequiredSlots(_ binding: GestureBinding) -> Bool {
        if let slots = binding.slotBindings {
            return slots.contains { connection in
                guard connection.slot.required else { return false }
                return action(connection.actionID)?.type != .raycastCommand
            }
        }
        return binding.referencedActionIDs.contains { id in
            guard let action = actions.first(where: { $0.id == id }), action.templateSlot?.required == true else { return false }
            return !action.isEnabled || !action.isConfigured
        }
    }

    /// Reads effective settings without materializing an owner or granting execution.
    func effectiveGestures(for profile: AppProfile) -> [GestureBinding] {
        (try? ConfigurationResolver.resolve(self, mode: .inspect(target: .profile(profile.id))).edges.map(\.binding)) ?? []
    }

}

/// Configuration dependencies, including disabled assignments; independent of runtime eligibility.
struct ActionReference: Equatable, Identifiable {
    enum Location: Hashable { case gesture(GestureStartRegion), dial }
    enum Origin: Equatable { case direct, inherited }
    struct ID: Hashable { let profileID: String; let location: Location }
    let profileID: String
    let bundleIdentifier: String?
    let location: Location
    let origin: Origin
    let isEnabled: Bool
    var id: ID { .init(profileID: profileID, location: location) }
}

extension SpiraConfiguration {
    func actionReferences(to actionID: String) -> [ActionReference] {
        profiles.flatMap { profile in
            var references = effectiveGestures(for: profile).filter { $0.referencedActionIDs.contains(actionID) }.map { binding in
                ActionReference(profileID: profile.id, bundleIdentifier: profile.bundleIdentifier,
                    location: .gesture(binding.startRegion),
                    origin: profile.gestureBindings.contains { $0.startRegion == binding.startRegion } ? .direct : .inherited,
                    isEnabled: profile.isEnabled && binding.isEnabled)
            }
            if dialConfiguration(for: profile).actionIDs.contains(actionID) {
                references.append(.init(profileID: profile.id, bundleIdentifier: profile.bundleIdentifier, location: .dial,
                    origin: profile.dial == nil ? .inherited : .direct,
                    isEnabled: profile.isEnabled && dialPreview(for: profile).isEnabled))
            }
            return references
        }
    }
}
