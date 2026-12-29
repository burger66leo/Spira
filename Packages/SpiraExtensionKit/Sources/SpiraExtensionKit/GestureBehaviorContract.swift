import Foundation

/// Resolved execution semantics, independent of editor `mode` and provider names.
/// A closed route derives its policies so unsupported policy combinations cannot be constructed.
public struct GestureBehaviorContract: Codable, Equatable {
    public enum Route: String, Codable, CaseIterable {
        case tapCommand, stageCommand, continuousValue, shuttleControl
    }
    public enum Interaction: String, Codable { case tap, stage, continuous, shuttle }
    public enum Target: String, Codable { case command, scalar }
    public enum UpdatePolicy: String, Codable {
        case tapRelease, stageTransitions, continuousProgress
    }
    public enum CommitPolicy: String, Codable { case releaseTap, releaseSelection, releaseOrRestore, stopOnRelease }
    public static let currentVersion = 3
    public let route: Route
    public let presentation: InteractionDefinition.Presentation
    public init(route: Route, presentation: InteractionDefinition.Presentation? = nil) {
        self.route = route
        self.presentation = presentation ?? (route == .stageCommand || route == .tapCommand ? .regions : .rail)
    }
    public var requiredForegroundBundleIdentifier: String? { route == .shuttleControl ? "com.blackmagic-design.DaVinciResolve" : nil }
    public var version: Int { Self.currentVersion }
    public var interaction: Interaction {
        switch route { case .tapCommand: .tap; case .stageCommand: .stage; case .continuousValue: .continuous; case .shuttleControl: .shuttle }
    }
    public var target: Target {
        switch route { case .tapCommand, .stageCommand, .shuttleControl: .command; case .continuousValue: .scalar }
    }
    public var updatePolicy: UpdatePolicy {
        switch route {
        case .tapCommand: .tapRelease
        case .stageCommand, .shuttleControl: .stageTransitions
        case .continuousValue: .continuousProgress
        }
    }
    public var commitPolicy: CommitPolicy {
        switch route { case .tapCommand: .releaseTap; case .stageCommand: .releaseSelection; case .shuttleControl: .stopOnRelease; default: .releaseOrRestore }
    }
    public var requiresValueSession: Bool { target != .command }
    public var usesStageLayout: Bool { presentation == .regions }
    private enum CodingKeys: String, CodingKey { case version, route, presentation }
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, ["version", "route", "presentation"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard try c.decode(Int.self, forKey: .version) == Self.currentVersion else {
            throw ExtensionDiagnostic(code: "unsupported_behavior_contract", path: wirePath(decoder.codingPath) + ".version", message: "Unsupported behavior contract version.")
        }
        route = try c.decode(Route.self, forKey: .route)
        presentation = try c.decode(InteractionDefinition.Presentation.self, forKey: .presentation)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(version, forKey: .version); try c.encode(route, forKey: .route)
        try c.encode(presentation, forKey: .presentation)
    }
}

extension InteractionDefinition {
    /// Resolve after validation. Tap activation takes precedence over its dormant motion recipe.
    public func behaviorContract(trigger: GestureTriggerConfiguration = .init()) -> GestureBehaviorContract {
        if trigger.activation == .tap { return .init(route: .tapCommand) }
        switch operation {
        case .staged, .rotary: return .init(route: .stageCommand, presentation: presentation)
        case .continuous: return .init(route: .continuousValue, presentation: presentation)
        case .shuttle: return .init(route: .shuttleControl, presentation: presentation)
        }
    }
}
