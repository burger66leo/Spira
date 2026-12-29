import Foundation
import Observation
import SpiraExtensionKit

struct SettingsApplication {
    let name: String
    let bundleIdentifier: String
    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || name.localizedStandardContains(query) || bundleIdentifier.localizedStandardContains(query)
    }
    func applying(to action: SpiraAction, replaceName: Bool) -> SpiraAction {
        var next = action
        next.configuration = .launchApplication(bundleIdentifier: bundleIdentifier)
        if replaceName { next.name = name }
        return next
    }
}

struct SettingsApplicationCatalog {
    var load: @MainActor ([String]) async -> [SettingsApplication]
    static let unavailable = Self(load: { _ in [] })
}

/// Explicit operations supplied by composition. No default singleton or platform fallback.
struct SettingsDependencies {
    var macOSShortcuts = SettingsMacOSShortcutCatalog.unavailable
    var applications = SettingsApplicationCatalog.unavailable
    var shortcutTesting = ShortcutTestTransport.unavailable
    var touchTransport = TrackpadObservationTransport.unavailable
    var load: () -> SpiraConfiguration
    var configurationAccess: SettingsConfigurationAccess
    var loadError: () -> String? = { nil }
    var missingLocalCommandPaths: ([ActionConfiguration]) -> [String] = { _ in [] }
    var openAuthorPackage: () throws -> ExtensionPackage? = { nil }
    var authorHostVersion = AuthoringCompatibility.minimumHostVersion
    var recoverConfiguration: (ConfigurationRecoveryAction) async throws -> Void = { _ in throw CancellationError() }
    var chooseApplication: () -> SettingsApplication?
    /// One immutable projection for package browsing, local delivery and every selector.
    var contentCatalog: (SpiraConfiguration, String, String) throws -> NativeContentCatalog = {
        try .init(configuration: $0, sources: .app, locale: $1, hostVersion: $2)
    }
    var raycast: RaycastConnectionTransport = .unavailable
    var nativeWindows = NativeWindowConnectionTransport.unavailable
    var loadHiddenGestureTemplates: () -> Set<String> = { [] }
    var saveHiddenGestureTemplates: (Set<String>) async throws -> Void = { _ in }
}


/// One editor owns one scan. Waiters share it; only its current generation may publish.
@MainActor @Observable final class ApplicationCatalogModel {
    private(set) var applications: [SettingsApplication] = []
    private(set) var loaded = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var selectedIDs: [String] = []
    @ObservationIgnored private var generation: UInt64 = 0

    func refresh(selectedIDs: [String], catalog: SettingsApplicationCatalog) async {
        if let task, self.selectedIDs == selectedIDs { await task.value; return }
        cancel()
        self.selectedIDs = selectedIDs
        let token = generation
        let task = Task { [weak self] in
            let result = await catalog.load(selectedIDs)
            guard !Task.isCancelled, let self, self.generation == token else { return }
            self.applications = result; self.loaded = true; self.task = nil
        }
        self.task = task
        await task.value
    }

    func cancel() {
        generation &+= 1; task?.cancel(); task = nil
        applications = []; loaded = false
    }

    deinit { task?.cancel() }
}

/// Persistence is available only to the document owner, never an editor or page.
struct SettingsPersistence {
    var configurationCatalog: ((SpiraConfiguration) throws -> NativeContentCatalog)? = nil
    var load: () -> SpiraConfiguration
    var loadError: () -> String?
    var configurationAccess: SettingsConfigurationAccess
    var recoverConfiguration: (ConfigurationRecoveryAction) async throws -> Void = { _ in throw CancellationError() }
}

/// Transport composition supplies all three paths; the document cannot save a raw snapshot.
struct SettingsConfigurationAccess {
    typealias Catalog = (SpiraConfiguration) throws -> NativeContentCatalog
    var perform: ([GestureConfigurationCommand], SpiraConfiguration, Catalog?) async throws -> SpiraConfiguration
    var prepare: ([GestureConfigurationCommand], SpiraConfiguration, Catalog?) async throws -> ConfigurationReview
    var confirm: (ConfigurationReview) async throws -> SpiraConfiguration
    var read: (() async throws -> SpiraConfiguration)? = nil
    var writeResult: ((UUID) async throws -> ConfigurationWriteOutcome)? = nil

    /// Inert Canvas/unit-test storage adapter. Planning is the same production planner.
    static func memory(load: @escaping () -> SpiraConfiguration,
                       acceptPrepared: @escaping (PreparedConfiguration) async throws -> Void) -> Self {
        let reviews = SettingsMemoryReviews()
        func prepare(_ operations: [GestureConfigurationCommand], _ previous: SpiraConfiguration, _ catalog: Catalog?) throws -> PreparedConfiguration {
            guard previous == load() else { throw ConfigurationStorageError.conflict }
            return try ConfigurationPlanner.prepare(operations, in: previous, catalog: catalog)
        }
        return .init(perform: { operations, previous, catalog in
            try Task.checkCancellation()
            let prepared = try prepare(operations, previous, catalog)
            if prepared.candidate != prepared.previous { try await acceptPrepared(prepared) }
            return load()
        }, prepare: { operations, previous, catalog in
            let review = ConfigurationReview(handle: UUID(), prepared: try prepare(operations, previous, catalog))
            reviews.current = review
            return review
        }, confirm: { review in
            guard let retained = reviews.current, retained.handle == review.handle, retained.prepared.previous == load() else { throw ConfigurationStorageError.conflict }
            reviews.current = nil
            if retained.prepared.candidate != retained.prepared.previous { try await acceptPrepared(retained.prepared) }
            return load()
        }, read: { load() })
    }
}
private final class SettingsMemoryReviews { var current: ConfigurationReview? }

struct ActionEditorDependencies {
    var macOSShortcuts = SettingsMacOSShortcutCatalog.unavailable
    var applications = SettingsApplicationCatalog.unavailable
    var shortcutTesting = ShortcutTestTransport.unavailable
    var raycast = RaycastConnectionTransport.unavailable
    var nativeWindows = NativeWindowConnectionTransport.unavailable
}
struct SettingsObservationDependencies {
    var touchTransport = TrackpadObservationTransport.unavailable
}
extension SettingsDependencies {
    var persistence: SettingsPersistence {
        .init(configurationCatalog: { try contentCatalog($0, LocalizationContext.locale.identifier, authorHostVersion) },
              load: load, loadError: loadError, configurationAccess: configurationAccess, recoverConfiguration: recoverConfiguration)
    }
    var editor: ActionEditorDependencies {
        .init(macOSShortcuts: macOSShortcuts, applications: applications,
              shortcutTesting: shortcutTesting, raycast: raycast, nativeWindows: nativeWindows)
    }
    var observation: SettingsObservationDependencies {
        .init(touchTransport: touchTransport)
    }
}

/// User-confirmed recovery is separate from ordinary editor commits.
enum ConfigurationRecoveryAction { case retry, restore, rebuild }
