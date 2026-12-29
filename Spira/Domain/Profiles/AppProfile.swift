import Foundation
import SpiraExtensionKit

/// Profile owns applicability and overrides; actions and gestures have no App policy.
/// A single owner for inheritance, customization and disabled retained settings.
enum ProfileOverride<Value: Codable & Equatable>: Codable, Equatable {
    case inherit
    case custom(Value)
    case disabled(Value?)
    private enum CodingKeys: String, CodingKey { case mode, settings }
    private enum Mode: String, Codable { case inherit, custom, disabled }
    var settings: Value? {
        switch self { case .inherit: nil; case .custom(let value): value; case .disabled(let value): value }
    }
    var isDisabled: Bool { if case .disabled = self { return true }; return false }
    func mapSettings(_ transform: (Value) throws -> Value) rethrows -> Self {
        switch self {
        case .inherit: return .inherit
        case .custom(let value): return .custom(try transform(value))
        case .disabled(let value): return .disabled(try value.map(transform))
        }
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(Mode.self, forKey: .mode) {
        case .inherit: try checkNativeFields(decoder, ["mode"]); self = .inherit
        case .custom: try checkNativeFields(decoder, ["mode", "settings"]); self = .custom(try c.decode(Value.self, forKey: .settings))
        case .disabled: try checkNativeFields(decoder, ["mode", "settings"]); self = .disabled(try c.decodeIfPresent(Value.self, forKey: .settings))
        }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .inherit: try c.encode(Mode.inherit, forKey: .mode)
        case .custom(let value): try c.encode(Mode.custom, forKey: .mode); try c.encode(value, forKey: .settings)
        case .disabled(let value): try c.encode(Mode.disabled, forKey: .mode); try c.encodeIfPresent(value, forKey: .settings)
        }
    }
}

/// Profiles own App applicability and explicit interaction overrides. Editor collections are projections.
struct AppProfile: Codable, Equatable, Identifiable {
    var id: String
    var bundleIdentifier: String?
    var edges: [GestureStartRegion: ProfileOverride<GestureBinding>] = [:]
    var dialOverride: ProfileOverride<DialConfiguration> = .inherit
    var isEnabled: Bool
    static let defaultID = "default"
    var isDefault: Bool { id == Self.defaultID }
    var gestureBindings: [GestureBinding] {
        GestureStartRegion.edges.compactMap { region in
            guard var binding = edges[region]?.settings else { return nil }
            binding.isEnabled = !isDefault || edges[region]?.isDisabled != true
            return binding
        }
    }
    var disabledGestureRegions: [GestureStartRegion] {
        GestureStartRegion.edges.filter { edges[$0]?.isDisabled == true }
    }
    var dial: DialConfiguration? { dialOverride.settings }
    var isDialEnabled: Bool { !dialOverride.isDisabled }
    mutating func storeDial(_ value: DialConfiguration?) {
        if dialOverride.isDisabled { dialOverride = .disabled(value) }
        else { dialOverride = value.map(ProfileOverride.custom) ?? .inherit }
    }
    mutating func setDialEnabled(_ enabled: Bool) {
        if enabled { dialOverride = dial.map(ProfileOverride.custom) ?? .inherit }
        else { dialOverride = .disabled(dial) }
    }
    func mappingOwnedActions(_ transform: (SpiraAction) throws -> SpiraAction) rethrows -> Self {
        var profile = self
        profile.dialOverride = try dialOverride.mapSettings { original in
            var dial = original; dial.localActions = try original.localActions.map(transform); return dial
        }
        for edge in GestureStartRegion.edges {
            profile.edges[edge] = try edges[edge].map { try $0.mapSettings { original in
                var binding = original; binding.localActions = try original.localActions.map(transform); return binding
            } }
        }
        return profile
    }
    func gestureMode(for region: GestureStartRegion) -> ProfileGestureMode {
        switch edges[region] ?? .inherit {
        case .inherit: .inherit
        case .custom: .custom
        case .disabled: .disabled
        }
    }
    mutating func storeGesture(_ binding: GestureBinding) {
        var stored = binding; stored.isEnabled = true
        edges[binding.startRegion] = binding.isEnabled ? .custom(stored) : .disabled(stored)
    }
    init(id: String, bundleIdentifier: String?, edges: [GestureStartRegion: ProfileOverride<GestureBinding>] = [:],
         dialOverride: ProfileOverride<DialConfiguration> = .inherit, isEnabled: Bool) {
        self.id = id; self.bundleIdentifier = bundleIdentifier; self.edges = edges
        self.dialOverride = dialOverride; self.isEnabled = isEnabled
    }
    private enum CodingKeys: String, CodingKey { case id, bundleIdentifier, edges, dial, isEnabled }
    init(from decoder: Decoder) throws {
        try checkNativeFields(decoder, ["id", "bundleIdentifier", "edges", "dial", "isEnabled"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        bundleIdentifier = try c.decodeIfPresent(String.self, forKey: .bundleIdentifier)
        guard id == Self.defaultID || bundleIdentifier != nil else {
            throw DecodingError.keyNotFound(CodingKeys.bundleIdentifier, .init(codingPath: decoder.codingPath, debugDescription: "App identity is required"))
        }
        let wireEdges = try c.decode([String: ProfileOverride<GestureBinding>].self, forKey: .edges)
        for (key, value) in wireEdges {
            guard let region = GestureStartRegion(rawValue: key), GestureStartRegion.edges.contains(region),
                  value.settings.map({ $0.startRegion == region && $0.id == key }) ?? true else {
                throw ExtensionDiagnostic(code: "invalid_profile_edge", path: "edges", message: "Invalid Profile edge identity")
            }
            if case .inherit = value {} else { edges[region] = value }
        }
        dialOverride = try c.decode(ProfileOverride<DialConfiguration>.self, forKey: .dial)
        isEnabled = try c.decode(Bool.self, forKey: .isEnabled)
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encodeIfPresent(bundleIdentifier, forKey: .bundleIdentifier)
        var wire: [String: ProfileOverride<GestureBinding>] = [:]
        for region in GestureStartRegion.edges { wire[region.rawValue] = edges[region] ?? .inherit }
        try c.encode(wire, forKey: .edges); try c.encode(dialOverride, forKey: .dial)
        try c.encode(isEnabled, forKey: .isEnabled)
    }
}

struct DialConfiguration: Codable, Equatable {
    var definition: InteractionDefinition
    var localActions: [SpiraAction]
    var scope: ExecutionScope
    var origin: ContentOrigin?
    var appearance: ContentAppearanceState
    var hapticEnabled: Bool
    var actionIDs: [String] {
        get { definition.actionIDs }
        set { definition.operation = .rotary(newValue) }
    }
    init(actionIDs: [String], localActions: [SpiraAction] = [], scope: ExecutionScope = .universal,
         origin: ContentOrigin? = nil, appearance: ContentAppearanceState = .init(), hapticEnabled: Bool = true) {
        definition = .rotary(actionIDs); self.localActions = localActions; self.scope = scope; self.origin = origin
        self.appearance = appearance; self.hapticEnabled = hapticEnabled
    }
    private enum CodingKeys: String, CodingKey { case definition, localActions, scope, origin, appearance, hapticEnabled }
    init(from decoder: Decoder) throws {
        try checkNativeFields(decoder, ["definition", "localActions", "scope", "origin", "appearance", "hapticEnabled"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        definition = try c.decode(InteractionDefinition.self, forKey: .definition)
        guard case .rotary = definition.operation else { throw ExtensionDiagnostic(code: "invalid_dial_definition", path: "dial.definition", message: "Dial requires rotary selection.") }
        localActions = try c.decode([SpiraAction].self, forKey: .localActions)
        scope = try c.decode(ExecutionScope.self, forKey: .scope); origin = try c.decodeIfPresent(ContentOrigin.self, forKey: .origin)
        appearance = try c.decode(ContentAppearanceState.self, forKey: .appearance)
        hapticEnabled = try c.decode(Bool.self, forKey: .hapticEnabled)
    }
}

/// Immutable definitions captured at contact start, shared by selection and execution.
struct ResolvedDial {
    func resolved(configuration: GestureConfiguration = .standard) -> CompiledInteraction {
        .rotation(dial: self, configuration: configuration)
    }
    let configuration: DialConfiguration
    let actions: [SpiraAction]
    var isEnabled: Bool = true
}

/// Frozen profile policy for candidate selection, presentation and dispatch.
struct ProfileApplicationContext: Equatable {
    let profileID: String
    let bundleIdentifier: String?
    var overriddenApplications: [String] = []
    func matches(_ application: String?) -> Bool {
        if let bundleIdentifier { return application == bundleIdentifier }
        return !overriddenApplications.contains(application ?? "")
    }
}

/// One resolved configuration captured once for the complete contact, including handoff.
struct ResolvedInteractionProfile {
    let context: ProfileApplicationContext
    let gestures: [ResolvedGesture]
    let dial: ResolvedDial
}

enum ConfigurationDestination: Codable, Equatable, Hashable {
        case global, application(String)
        init(profile: AppProfile) { self = profile.bundleIdentifier.map(Self.application) ?? .global }
        var bundleIdentifier: String? { if case .application(let id) = self { return id }; return nil }
        func matches(_ profile: AppProfile) -> Bool { profile.bundleIdentifier == bundleIdentifier }
        private enum CodingKeys: String, CodingKey { case kind, bundleIdentifier }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            switch try c.decode(String.self, forKey: .kind) {
            case "global": try checkNativeFields(decoder, ["kind"]); self = .global
            case "application":
                try checkNativeFields(decoder, ["kind", "bundleIdentifier"])
                let id = try c.decode(String.self, forKey: .bundleIdentifier)
                guard ExecutionScope.validBundleIdentifier(id) else { throw ExtensionDiagnostic(code: "invalid_destination", path: "destination", message: "Choose one exact App.") }
                self = .application(id)
            default: throw ExtensionDiagnostic(code: "invalid_destination", path: "destination", message: "Choose Global or one App.")
            }
        }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .global: try c.encode("global", forKey: .kind)
            case .application(let id): try c.encode("application", forKey: .kind); try c.encode(id, forKey: .bundleIdentifier)
            }
        }

    }
