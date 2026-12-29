import Foundation
import SpiraExtensionKit

enum TemplateCenterRoute: Hashable { case category(GestureContentCategory), search }

/// Catalog identity is independent of the currently selected App/Profile.
enum TemplateLibraryItem: Equatable {
    case template(GestureSourceReference)
    case kit(String)
    case package(String)
}

/// One explicit use flow captures the content and configuration being reviewed.
struct GestureApplicationContext: Identifiable {
    let id = UUID()
    let item: TemplateLibraryItem
    let previous: SpiraConfiguration
    let definitions: [GestureSourceDefinition]
    var nativeSource: NativeContentPackage? = nil

    var definition: GestureSourceDefinition? {
        guard case .template(let reference) = item else { return nil }
        return definitions.first { $0.reference == reference }
    }
    func targets(in destination: ConfigurationDestination) -> [GestureBinding] {
        guard let definition, definition.allows(destination),
              let resolved = try? ConfigurationResolver.resolve(previous, mode: .inspect(target: destination.inspectionTarget)) else { return [] }
        return resolved.edges.map(\.binding).filter { definition.supports($0.startRegion) }
    }
}

struct TemplateApplicationReview {
    let contextID: UUID
    let destination: ConfigurationDestination
    let profileID: String
    let before: GestureBinding?
    let after: GestureBinding?
    var region: GestureStartRegion { before?.startRegion ?? .center }
    let candidate: SpiraConfiguration
    let review: ConfigurationReview
}

struct StandaloneDialApplication: Equatable {
    let definition: GestureSourceDefinition
    let bundleID: String
    let previous: SpiraConfiguration

    init?(package: NativeContentPackage, definition: GestureSourceDefinition, previous: SpiraConfiguration) {
        guard package.source == .bundled, package.gestures.contains(definition), definition.isDial,
              let ids = definition.scope.bundleIdentifiers, ids.count == 1,
              definition.allows(.application(ids[0])), definition.actions.allSatisfy(\.isConfigured) else { return nil }
        self.definition = definition
        bundleID = ids[0]
        self.previous = previous
    }

    var destination: ConfigurationDestination { .application(bundleID) }
    var profile: AppProfile? { previous.profiles.first { destination.matches($0) } }
    var replacesStoredDial: Bool { profile?.dialOverride.settings != nil }
    var effectiveDial: ResolvedDial? {
        try? ConfigurationResolver.resolve(previous, mode: .inspect(target: destination.inspectionTarget)).dial
    }
    var actions: [SpiraAction] {
        definition.interaction.actionIDs.compactMap { id in definition.actions.first { $0.id == id } }
    }
    func applicationCommands() -> [GestureConfigurationCommand] {
        let profileID = profile?.id ?? UUID().uuidString
        var commands: [GestureConfigurationCommand] = []
        if profile == nil { commands.append(.profileCreate(id: profileID, bundleIdentifier: bundleID)) }
        commands.append(.applyGesture(reference: definition.reference, destination: destination, placement: .dial))
        commands.append(.dialEnabled(profileID: profileID, enabled: true))
        return commands
    }

    func matchesSavedDial(in configuration: SpiraConfiguration) -> Bool {
        guard let savedProfile = configuration.profiles.first(where: { destination.matches($0) }),
              let dial = savedProfile.dial, let effectiveDial,
              dial.origin == definition.origin, dial.scope == definition.scope, dial.appearance == definition.appearance,
              savedProfile.isDialEnabled, dial.hapticEnabled == effectiveDial.configuration.hapticEnabled,
              savedProfile.isEnabled == (profile?.isEnabled ?? true), dial.actionIDs.count == actions.count else { return false }
        return zip(dial.actionIDs, actions).allSatisfy { id, expected in
            guard let saved = dial.localActions.first(where: { $0.id == id }) else { return false }
            var expected = expected
            expected.id = id
            return saved == expected
        }
    }
}

struct GestureKitApplicationContext: Identifiable {
    let id = UUID()
    let definition: PackageConfigurationDefinition
    let previous: SpiraConfiguration
    let definitions: [GestureSourceDefinition]
    var externalPackage: ExtensionPackage? = nil
    var nativeSource: NativeContentPackage? = nil
    var localCommands: [ActionConfiguration] {
        let references = Set(definition.edges.map(\.gesture))
        let actions = definition.dialActions + definitions.filter { references.contains($0.reference) }.flatMap(\.actions)
        return actions.filter { $0.type == .localCommand }.map(\.configuration)
    }
    var localPaths: [String] {
        Array(Set(localCommands.flatMap { configuration -> [String] in
            guard case .localCommand(let executable, _, let files) = configuration else { return [] }
            return [executable] + files
        })).sorted()
    }
    func candidate(choices: PackageConfigurationChoices, paths: [String: String] = [:]) throws -> SpiraConfiguration {
        var operations: [GestureConfigurationCommand] = []
        if let package = externalPackage, !previous.sourcePackages.contains(package) { operations.append(.storePackage(package)) }
        operations.append(.configuration(id: definition.id, choices: choices, paths: paths))
        return try ConfigurationPlanner.prepare(operations, in: previous, catalog: {
            try NativeContentCatalog(configuration: $0, sources: .app, locale: LocalizationContext.locale.identifier, hostVersion: AuthoringCompatibility.minimumHostVersion)
        }).candidate
    }

    func newLocalCommands(in candidate: SpiraConfiguration) -> [ActionConfiguration] {
        let existing = Set(previous.actions.map(\.id))
        return candidate.actions.filter { !existing.contains($0.id) && $0.type == .localCommand }.map(\.configuration)
    }
    var choices: PackageConfigurationChoices {
        let destination: ConfigurationPlanner.Target
        switch definition.scope { case .universal: destination = .global; case .applications(let ids):
            destination = ids.sorted().map(ConfigurationDestination.application).first { PackageConfigurationPlanner.allows(definition, destination: $0, definitions: definitions) } ?? .application(ids.sorted()[0]) }
        return PackageConfigurationPlanner.defaults(for: definition, in: previous, destination: destination)
    }
    var profile: AppProfile? { previous.profiles.first { choices.destination.matches($0) } }
}
struct GestureKitApplicationReview {
    var paths: [String: String] = [:]
    let contextID: UUID
    let choices: PackageConfigurationChoices
    let candidate: SpiraConfiguration
    let review: ConfigurationReview
}
extension PackageConfigurationDefinition {
    var displayTitle: String { localized(title, locale: LocalizationContext.locale.identifier) }
    var displaySummary: String { localized(summary, locale: LocalizationContext.locale.identifier) }
}

/// Browsing scope is UI state; a nonempty search spans all reusable content kinds.
enum TemplateCenterSection: CaseIterable, Hashable {
    case appConfigurations, gestures, packages
    var title: LocalizedStringResource {
        switch self {
        case .appConfigurations: L10n.Settings.configurations
        case .gestures: L10n.Settings.gestureTemplates
        case .packages: L10n.Settings.extensionPackages
        }
    }
}

struct TemplateLibraryResults {
    let appConfigurations: [PackageConfigurationDefinition]
    let gestures: [GestureSourceDefinition]
    var isEmpty: Bool { appConfigurations.isEmpty && gestures.isEmpty }

    init(query: String, section: TemplateCenterSection, category: GestureContentCategory? = nil,
         definitions: [GestureSourceDefinition], presets: [PackageConfigurationDefinition]) {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        func matches(_ fields: [String]) -> Bool {
            needle.isEmpty || fields.contains { $0.localizedStandardContains(needle) }
        }
        func actionTerms(_ action: SpiraAction) -> [String] {
            [action.name, action.nameResource.map { String(localized: $0) } ?? action.name]
        }
        func terms(_ definition: GestureSourceDefinition) -> [String] {
            [definition.displayTitle, definition.externalSummary ?? String(localized: definition.summary),
             definition.category.displayName, definition.reference.source.packageID, definition.reference.gestureID] + definition.actions.flatMap(actionTerms)
        }
        let searching = !needle.isEmpty
        appConfigurations = searching || section == .appConfigurations ? presets.filter { preset in
            let contents = definitions.filter { definition in preset.edges.contains { $0.gesture == definition.reference } }
            return matches([preset.displayTitle, preset.displaySummary, preset.scope == .universal ? "" : String(describing: preset.scope)]
                + Array(preset.title.values) + Array(preset.summary.values) + contents.flatMap(terms) + preset.dialActions.flatMap(actionTerms))
        } : []
        gestures = searching || section == .gestures ? definitions.filter { definition in
            let parents = presets.filter { preset in preset.edges.contains { $0.gesture == definition.reference } }
            return (category == nil || definition.category == category) && matches(terms(definition)
                + parents.flatMap { [$0.displayTitle, $0.displaySummary] + Array($0.title.values) })
        } : []
    }
}

struct PackageOperationUseContext: Identifiable {
    let id = UUID()
    let selection: PackageOperationSelection
    let previous: SpiraConfiguration
}

/// The source review captures bytes as values and never plans executable settings.
struct AuthorSourceReview: Identifiable {
    let id = UUID()
    let package: ExtensionPackage
    let previous: SpiraConfiguration
    let candidate: SpiraConfiguration
    let content: ExtensionPackageContent
    let review: ConfigurationReview
    init(package: ExtensionPackage, review: ConfigurationReview) throws {
        self.package = package; self.review = review
        previous = review.prepared.previous; candidate = review.prepared.candidate
        content = try package.content()
    }
}

struct BuiltInPackageUpdateReview: Identifiable {
    let id = UUID()
    let offers: [NativePackageOffer]
    let review: ConfigurationReview
    var previous: SpiraConfiguration { review.prepared.previous }
}
