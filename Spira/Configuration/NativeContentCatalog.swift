import Foundation
import SpiraExtensionKit

struct NativeContentPackage: Equatable, Identifiable {
    enum Source: Equatable { case bundled, imported }
    struct Operation: Equatable, Identifiable { let id: String; let action: SpiraAction }
    struct Configuration: Equatable, Identifiable {
        let definition: ExtensionConfiguration
        let edges: [PackageConfigurationDefinition.Edge]
        let dialGesture: GestureSourceDefinition?
        var id: String { definition.id }
        var dialActions: [SpiraAction] { dialGesture?.actions ?? [] }
    }
    let package: ExtensionPackage
    let source: Source
    let pin: PackageSourcePin
    let operations: [Operation]
    let gestures: [GestureSourceDefinition]
    let configurations: [Configuration]
    var id: String { package.manifest.id }
    var configuredOperations: [Operation] { operations.filter { $0.action.isConfigured } }
    init(package: ExtensionPackage, source: Source, locale: String) throws {
        let content = try package.content()
        self.package = package; self.source = source; pin = try GestureSourceAdapter.sourcePin(package)
        gestures = try GestureSourceAdapter.definitions(from: package, locale: locale)
        operations = try content.operations.map { .init(id: $0.id, action: try GestureSourceAdapter.action($0, package: package, locale: locale)) }
        let values = gestures
        configurations = try content.configurations.map { definition in
            let edges = try definition.edges.map { edge -> PackageConfigurationDefinition.Edge in
                guard let region = GestureStartRegion(rawValue: edge.region), let gesture = values.first(where: { $0.reference.gestureID == edge.gestureID && !$0.isDial }) else { throw ConfigurationOperationError.invalidFormat }
                return .init(region: region, gesture: gesture.reference)
            }
            let dial = definition.dialGestureID.flatMap { id in values.first { $0.reference.gestureID == id && $0.isDial } }
            return .init(definition: definition, edges: edges, dialGesture: dial)
        }
    }
    static func imported(_ package: ExtensionPackage, locale: String) throws -> Self { try .init(package: package, source: .imported, locale: locale) }
    func applicationID(for configuration: Configuration) -> String { id + "/" + configuration.id }
    func application(for configuration: Configuration) -> PackageConfigurationDefinition {
        .init(id: applicationID(for: configuration), source: pin, scope: package.manifest.scope,
            title: configuration.definition.title, summary: configuration.definition.summary,
            edges: configuration.edges, dialGesture: configuration.dialGesture)
    }
}

struct NativeContentCatalog: Equatable {
    let packages: [NativeContentPackage]
    let gestures: [GestureSourceDefinition]
    let configurations: [PackageConfigurationDefinition]
    let offers: [NativePackageOffer]
    static let empty = try! NativeContentCatalog(bundled: [], imported: [], locale: "en")
    static func source(for reference: GestureSourceReference, in packages: [NativeContentPackage]) -> NativeContentPackage? {
        packages.first { $0.pin == reference.source && $0.gestures.contains { $0.reference == reference } }
    }
    init(bundled: [NativeContentPackage], imported: [ExtensionPackage], locale: String) throws {
        packages = try bundled + imported.map { try NativeContentPackage.imported($0, locale: locale) }
        guard Set(packages.map(\.id)).count == packages.count else { throw ExtensionDiagnostic(code: "package_identity_conflict", path: "sourceEntries", message: "Source IDs must be unique.") }
        gestures = packages.flatMap(\.gestures); configurations = packages.flatMap { unit in unit.configurations.map { unit.application(for: $0) } }; offers = []
    }
    init(configuration: SpiraConfiguration, sources: NativeContentSources, locale: String, hostVersion: String) throws {
        packages = try configuration.sourceEntries.map { try .init(package: $0.package, source: $0.acquisition == .appResource ? .bundled : .imported, locale: locale) }
        gestures = packages.flatMap(\.gestures); configurations = packages.flatMap { unit in unit.configurations.map { unit.application(for: $0) } }
        offers = sources.offers.map { package in .init(package: package, installed: configuration.sourcePackages.first { $0.manifest.id == package.manifest.id }, hostVersion: hostVersion) }
    }
#if DEBUG
    init(testing snapshot: Self, gestures: [GestureSourceDefinition], configurations: [PackageConfigurationDefinition]) {
        packages = snapshot.packages; offers = snapshot.offers; self.gestures = gestures; self.configurations = configurations
    }
#endif
}

struct GestureSourceDefinition: Identifiable, Equatable {
    let reference: GestureSourceReference
    let definition: ExtensionGesture
    let actions: [SpiraAction]
    let scope: ExecutionScope
    let appearance: ContentAppearanceState
    let locale: String
    var id: String { reference.source.packageID + "/" + reference.gestureID }
    var isDial: Bool { definition.type == .dial }
    var title: LocalizedStringResource { L10n.Settings.behaviorTemplate }
    var summary: LocalizedStringResource { L10n.Settings.customBehaviorHelp }
    var displayTitle: String { GestureSourceAdapter.localized(definition.title, locale: locale) }
    var externalTitle: String? { displayTitle }
    var externalSummary: String? { GestureSourceAdapter.localized(definition.summary, locale: locale) }
    var icon: ExtensionIcon { appearance.icon ?? .systemSymbol(isDial ? "circle.dotted" : "hand.draw") }
    var origin: ContentOrigin { reference.origin }
    var category: GestureContentCategory {
        guard case .edge(let value) = definition.definition else { return .automation }
        switch value.category { case "windows": return .windows; case "volume": return .volume; case "brightness": return .brightness; default: return .automation }
    }
    var axis: GestureAxis? { if case .edge(let value) = definition.definition { return value.axis.flatMap(GestureAxis.init(rawValue:)) }; return nil }
    var interaction: InteractionDefinition {
        switch definition.definition { case .edge(let value): return value.interaction; case .dial(let value): return .rotary(value.operationIDs) }
    }
    var actionSlots: [GestureActionSlot] { actions.compactMap(\.templateSlot) }
    func matches(origin: ContentOrigin?) -> Bool { origin == self.origin }
    func supports(_ edge: GestureStartRegion) -> Bool { isDial ? edge == .center : GestureStartRegion.edges.contains(edge) && (axis == nil || axis == edge.requiredAxis) }
    func allows(_ destination: ConfigurationDestination) -> Bool {
        guard scope.allows(destination: destination.bundleIdentifier) else { return false }
        let required = interaction.behaviorContract().requiredForegroundBundleIdentifier
        return required == nil || destination.bundleIdentifier == nil || destination.bundleIdentifier == required
    }
}

struct PackageConfigurationDefinition: Equatable, Identifiable {
    struct Edge: Equatable { let region: GestureStartRegion; let gesture: GestureSourceReference }
    let id: String
    let source: PackageSourcePin
    let scope: ExecutionScope
    let title: [String: String]
    let summary: [String: String]
    let edges: [Edge]
    let dialGesture: GestureSourceDefinition?
    var packageID: String { source.packageID }
    var dialActions: [SpiraAction] { dialGesture?.actions ?? [] }
}
struct PackageConfigurationChoices: Codable, Equatable {
    var edges: Set<GestureStartRegion>
    var dial: Bool
    var destination: ConfigurationDestination
}

struct NativeContentSources {
    var offers: [ExtensionPackage]
    static var app: Self { .init(offers: AppPackageResources.allPackages) }
}

/// A candidate's state is projected with the same host/version gates used by source review.
struct NativePackageOffer: Equatable, Identifiable {
    enum State: Equatable {
        case available, installed, updateAvailable, newerInstalled, unavailable(String)
        var canReview: Bool { self == .available || self == .updateAvailable }
    }
    let package: ExtensionPackage
    let installed: ExtensionPackage?
    let state: State
    var id: String { package.manifest.id }
    init(package: ExtensionPackage, installed: ExtensionPackage?, hostVersion: String) {
        self.package = package; self.installed = installed
        if let issue = ExtensionPackageValidator.validate(package).first {
            state = .unavailable(issue.localizedDescription); return
        }
        if let installed, let saved = SemanticVersion(installed.manifest.version),
           let candidate = SemanticVersion(package.manifest.version), saved >= candidate {
            if saved > candidate { state = .newerInstalled; return }
            if (try? installed.canonicalContentData()) == (try? package.canonicalContentData()) { state = .installed; return }
        }
        do {
            if let issue = AuthoringCompatibility.diagnostics(package, hostVersion: hostVersion).first { throw issue }
            try PackageSourceLifecycle.check(package, replacing: installed)
            state = installed == nil ? .available : .updateAvailable
        } catch { state = .unavailable(error.localizedDescription) }
    }
}

extension GestureContentCategory {
    static var allCases: [Self] { [.windows, .volume, .brightness, .automation] }
}

extension GestureBinding {
    func resolvedGesture(actions: [SpiraAction] = []) -> ResolvedGesture? {
        ResolvedGesture(binding: self, actions: actions)
    }
    var resolvedSnapshot: ResolvedGestureBinding? { resolvedGesture()?.snapshot }
}
extension GestureStageLayout {
    init(binding: GestureBinding) {
        self.init(binding: .init(source: binding, interaction: binding.interaction))
    }
}

enum GestureContentCategory: Hashable, Identifiable {
    case windows, volume, brightness, automation
    case plugin(id: String, name: String, icon: String)
    var id: String {
        switch self {
        case .windows: "windows"
        case .volume: "volume"
        case .brightness: "brightness"
        case .automation: "automation"
        case .plugin(let id, _, _): id
        }
    }

}
