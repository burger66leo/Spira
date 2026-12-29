import SpiraExtensionKit
import Foundation

extension SpiraConfiguration {
    static var demo: SpiraConfiguration {
        do { return try makeDefaults(definitions: AppPackageResources.initialGestures) }
        catch { preconditionFailure("Invalid bundled starter configuration: \(error)") }
    }

    enum DefaultAssemblyError: Error, Equatable {
        case missingTemplate(GestureSourceReference)
        case incompatibleRegion(GestureStartRegion)
        case conflictingAction(String)
    }

    /// App composition selects templates; the catalog owns their recipes and Actions.
    static func makeDefaults(definitions: [GestureSourceDefinition]) throws -> SpiraConfiguration {
        let defaultActions = try NativeContentPackage.imported(AppPackageResources.starter, locale: "en").operations.map(\.action)
        let assignments: [(GestureStartRegion, GestureSourceReference)] = [
            (.top, AppPackageResources.gestureReference(packageID: "app.spira.windows", gestureID: "split")),
            (.left, AppPackageResources.gestureReference(packageID: "app.spira.windows", gestureID: "size")),
            (.right, AppPackageResources.gestureReference(packageID: "app.spira.windows", gestureID: "size")),
            (.bottom, AppPackageResources.gestureReference(packageID: "app.spira.windows", gestureID: "split"))
        ]
        var templateActions: [SpiraAction] = []
        let bindings = try assignments.map { edge, reference in
            guard let definition = definitions.first(where: { $0.reference == reference }) else {
                throw DefaultAssemblyError.missingTemplate(reference)
            }
            guard let axis = edge.requiredAxis, definition.supports(edge) else {
                throw DefaultAssemblyError.incompatibleRegion(edge)
            }
            for action in definition.actions {
                if let existing = templateActions.first(where: { $0.id == action.id }) {
                    guard existing == action else { throw DefaultAssemblyError.conflictingAction(action.id) }
                } else { templateActions.append(action) }
            }
            var binding = GestureBinding(id: edge.rawValue, startRegion: edge, fingerCount: 1,
                axis: axis,
                interaction: definition.interaction, editingPolicy: .authored(interaction: definition.interaction, actions: definition.actions), scope: definition.scope, origin: definition.origin,
                tuning: ContinuousControlTuning.defaults(for: definition.interaction),
                armingSeconds: 0, isEnabled: true, hapticEnabled: true, freezePointer: true)
            binding.appearance = definition.appearance
            return binding
        }
        var initial = try Self.materializing(actions: defaultActions + templateActions, profiles: [
            AppProfile(id: AppProfile.defaultID, bundleIdentifier: nil,
                edges: Dictionary(uniqueKeysWithValues: bindings.map { ($0.startRegion, .custom($0)) }),
                dialOverride: .custom(.init(actionIDs: [])), isEnabled: true)
        ], deterministic: true)
        initial.sourceEntries = AppPackageResources.initialPackages.map { .init(package: $0, acquisition: .appResource) }
        var ordinal = 0
        return try ConfigurationPlanner.prepare([
            .applyGesture(reference: AppPackageResources.gestureReference(packageID: "app.spira.starter", gestureID: "starter.basic"), destination: .global, placement: .dial)
        ], in: initial, catalog: { config in
            try NativeContentCatalog(configuration: config, sources: .app, locale: "en", hostVersion: AuthoringCompatibility.minimumHostVersion)
        }, allocateID: { defer { ordinal += 1 }; return defaultActions[ordinal].id }).candidate
    }
}

#if DEBUG
extension SpiraConfiguration {
    /// A populated workspace for tests and previews that exercise App switching.
    static var withSampleAppDials: Self {
        var configuration = Self.demo
        for (package, profileID, bundleID) in [(AppPackageResources.safari, "safari", "com.apple.Safari"),
                                                (AppPackageResources.finder, "finder", "com.apple.finder")] {
            let packageID = package.manifest.id
            let gesture = package.gestures.first { $0.type == .dial }!
            let reference = AppPackageResources.gestureReference(packageID: packageID, gestureID: gesture.id)
            var identifiers = ([profileID] + gesture.operationIDs).makeIterator()
            configuration = try! ConfigurationPlanner.prepare([
                .storeOffer(packageID),
                .applyGesture(reference: reference, destination: .application(bundleID), placement: .dial)
            ], in: configuration, catalog: {
                try NativeContentCatalog(configuration: $0, sources: .app, locale: "en", hostVersion: AuthoringCompatibility.minimumHostVersion)
            }, allocateID: { identifiers.next()! }).candidate
        }
        return configuration
    }
}
#endif
