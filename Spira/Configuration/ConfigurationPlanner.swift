import Foundation
import SpiraExtensionKit

/// One immutable value is used for the diff, review and eventual commit.
struct PreparedConfiguration: Codable {
    let previous: SpiraConfiguration
    let candidate: SpiraConfiguration
    let baseRevision: String
    let candidateRevision: String
    let changedPaths: [String]
    let resolvedIDs: [String: String]
}

struct ConfigurationWriteOutcome: Codable {
    enum Status: String, Codable { case inProgress, committed, notCommitted, unavailable }
    let status: Status
    var beforeRevision: String? = nil
    var committedRevision: String? = nil
    var resolvedIDs: [String: String]? = nil
    var diagnostic: ConfigurationControlDiagnostic? = nil
}

struct ConfigurationReview: Codable {
    let handle: UUID
    let prepared: PreparedConfiguration
}

/// Shared by native UI, automation and inert fixtures. No storage or authorization.
enum ConfigurationPlanner {
    static func prepare(_ operations: [GestureConfigurationCommand], in previous: SpiraConfiguration,
                        catalog: ((SpiraConfiguration) throws -> NativeContentCatalog)? = nil,
                        resolvedIDs: [String: String] = [:], allocateID: @escaping InteractionOwnership.AllocateID = { UUID().uuidString }) throws -> PreparedConfiguration {
        guard !operations.isEmpty else { throw ConfigurationOperationError.invalidFormat }
        let candidate = try GestureConfigurationCommand.applying(operations, to: previous, catalog: catalog, allocateID: allocateID)
        return try prepared(candidate, previous: previous, resolvedIDs: resolvedIDs)
    }

    typealias Target = ConfigurationDestination
    enum EdgeEdit {
        case enable, disable, inherit
        case patch(GestureParameterPatch)
        func command(profileID: String, edge: GestureStartRegion) -> GestureConfigurationCommand {
            switch self {
            case .enable: .enable(profileID: profileID, edge: edge)
            case .disable: .disable(profileID: profileID, edge: edge)
            case .inherit: .inherit(profileID: profileID, edge: edge)
            case .patch(let values): .patch(profileID: profileID, edge: edge, parameters: values, presentation: nil, valueMapping: nil)
            }
        }
    }
    static func prepareGesture(target: Target, edge: GestureStartRegion, edit: EdgeEdit,
                               in previous: SpiraConfiguration, catalog: ((SpiraConfiguration) throws -> NativeContentCatalog)? = nil, allocateID: @escaping InteractionOwnership.AllocateID = { UUID().uuidString }) throws -> PreparedConfiguration {
        let operations = gestureOperations(target: target, edge: edge, edit: edit, in: previous, allocateID: allocateID)
        if operations.isEmpty { return try prepared(previous, previous: previous) }
        return try prepare(operations, in: previous, catalog: catalog, allocateID: allocateID)
    }

    static func gestureOperations(target: Target, edge: GestureStartRegion, edit: EdgeEdit,
                                  in previous: SpiraConfiguration,
                                  allocateID: InteractionOwnership.AllocateID = { UUID().uuidString }) -> [GestureConfigurationCommand] {
        var operations: [GestureConfigurationCommand] = []
        let id: String
        switch target {
        case .global: id = AppProfile.defaultID
        case .application(let bundle):
            if let profile = previous.profiles.first(where: { $0.bundleIdentifier == bundle }) { id = profile.id }
            else {
                if case .inherit = edit { return [] }
                id = allocateID()
                operations.append(.profileCreate(id: id, bundleIdentifier: bundle))
            }
        }
        operations.append(edit.command(profileID: id, edge: edge))
        return operations
    }

    static func prepared(_ candidate: SpiraConfiguration, previous: SpiraConfiguration,
                         resolvedIDs: [String: String] = [:]) throws -> PreparedConfiguration {
        try ConfigurationValidator.validate(candidate)
        _ = try ConfigurationSnapshot.encodeForStorage(candidate)
        let before = try ConfigurationSnapshot(configuration: previous, loadError: nil)
        let after = try ConfigurationSnapshot(configuration: candidate, loadError: nil)
        return .init(previous: previous, candidate: candidate, baseRevision: before.revision,
                     candidateRevision: after.revision,
                     changedPaths: try ConfigurationJSONDiff.changedPaths(from: before.data, to: after.data),
                     resolvedIDs: resolvedIDs)
    }
}

/// Cancellation has one atomic boundary. A committed write cannot become cancelled.
final class ConfigurationCommitGate {
    private enum State { case pending, cancelled, committing, finished }
    private let lock = NSLock()
    private var state = State.pending
    var valid: Bool { lock.lock(); defer { lock.unlock() }; return state == .pending || state == .committing || state == .finished }
    var hasBegun: Bool { lock.lock(); defer { lock.unlock() }; return state == .committing || state == .finished }
    @discardableResult func cancel() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard state == .pending else { return false }
        state = .cancelled; return true
    }
    func begin() throws {
        lock.lock(); defer { lock.unlock() }
        guard state == .pending else { throw CancellationError() }
        state = .committing
    }
    func finish() { lock.lock(); state = .finished; lock.unlock() }
}


extension ConfigurationPlanner {
    /// Shared ordered semantic planning. All state, source admission, local
    /// references and ID allocation live here, never in a wire parser.
    static func prepareBatch(_ operations: [ConfigurationBatchOperation], in previous: SpiraConfiguration,
                             hostVersion: String, offers: [ExtensionPackage],
                             catalog: @escaping (SpiraConfiguration) throws -> NativeContentCatalog,
                             allocateID: @escaping InteractionOwnership.AllocateID = { UUID().uuidString }) throws -> PreparedConfiguration {
        guard !operations.isEmpty else { throw ConfigurationOperationError.invalidFormat }
        var next = previous, ids: [String: String] = [:]
        var profiles: [String: String] = [:], sources: [String: String] = [:]
        var seen = Set<String>()
        func fail(_ code: String) -> ConfigurationControlDiagnostic {
            .init(code: code, message: code.replacingOccurrences(of: "_", with: " "))
        }
        func hash(_ package: ExtensionPackage) throws -> String {
            ConfigurationSnapshot.revision(for: try package.canonicalContentData())
        }
        func source(_ reference: ConfigurationBatchOperation.Source) throws -> NativeContentPackage {
            let packages = try catalog(next).packages
            switch reference {
            case .result(let local):
                guard let id = sources[local], let package = packages.first(where: { $0.id == id }) else { throw fail("source_reference_unavailable") }
                return package
            case .current(let id, let version, let expectedHash):
                guard let package = packages.first(where: { $0.id == id }) else { throw fail("source_unavailable") }
                guard package.package.manifest.version == version, try hash(package.package) == expectedHash else { throw fail("source_changed") }
                return package
            }
        }
        func action(_ selection: ConfigurationBatchOperation.Action) throws -> (SpiraAction, PackageOperationSelection?) {
            switch selection {
            case .value(var value): value.id = allocateID(); return (value, nil)
            case .local(let id):
                guard let value = try next.extractedAction(id) else { throw fail("operation_not_found") }
                return (value, nil)
            case .preset(let id):
                guard let preset = next.savedActionPresets.first(where: { $0.id == id }) else { throw fail("preset_not_found") }
                var value = preset.action; value.id = allocateID(); value.name = preset.name; value.templateSlot = nil
                if case .needsLocalSetup = value.configuration { value.isEnabled = true }
                return (value, nil)
            case .source(let reference, let id):
                let package = try source(reference)
                guard let operation = package.operations.first(where: { $0.id == id }) else { throw fail("operation_not_found") }
                return (operation.action, .init(package: package, operationID: id))
            }
        }
        func apply(_ command: GestureConfigurationCommand) throws {
            next = try command.applying(to: next, catalog: catalog, validating: false, allocateID: allocateID)
        }
        func place(_ selection: ConfigurationBatchOperation.Action, at placement: ActionPlacement) throws {
            let (value, attribution) = try action(selection)
            try apply(.placeAction(action: value, placement: placement, prepared: nil,
                package: attribution?.package.package, operationID: attribution?.operationID))
        }
        for operation in operations {
            do {
            guard !operation.id.isEmpty, seen.insert(operation.id).inserted else { throw fail("duplicate_operation_id") }
            let profile: String?
            switch operation.profile {
            case .existing(let id): profile = id
            case .result(let local):
                guard let id = profiles[local] else { throw fail("profile_not_found") }; profile = id
            case nil: profile = nil
            }
            if let profile, !next.profiles.contains(where: { $0.id == profile }) { throw fail("profile_not_found") }
            func profileID() throws -> String { guard let profile else { throw fail("profile_required") }; return profile }
            func placement(_ slot: ConfigurationBatchOperation.Slot) throws -> ActionPlacement {
                .init(profileID: try profileID(), region: slot.edge, slot: slot.slot)
            }
            switch operation.intent {
            case .profileCreate(let bundle):
                guard bundle.range(of: ActionRegistry.bundleIdentifierPattern, options: .regularExpression) != nil,
                      !next.profiles.contains(where: { $0.bundleIdentifier == bundle }) else { throw fail("profile_conflict") }
                let id = allocateID(); try apply(.profileCreate(id: id, bundleIdentifier: bundle))
                profiles[operation.id] = id; ids[operation.id] = id
            case .profileEnabled(let enabled):
                let id = try profileID(); guard id != AppProfile.defaultID else { throw fail("global_profile_protected") }
                try apply(.profileEnabled(id: id, enabled: enabled))
            case .profileRemove:
                let id = try profileID(); guard id != AppProfile.defaultID else { throw fail("global_profile_protected") }
                try apply(.profileRemove(id: id))
            case .sourceStore(let supply, let updating):
                let package: ExtensionPackage
                switch supply {
                case .package(let value): package = value
                case .offer(let id):
                    guard let value = offers.first(where: { $0.manifest.id == id }) else { throw fail("offer_not_found") }; package = value
                }
                guard SemanticVersion(package.manifest.minimumHostVersion).map({ minimum in SemanticVersion(hostVersion).map { !($0 < minimum) } ?? false }) == true else { throw fail("host_version_unsupported") }
                guard next.sourcePackages.contains(where: { $0.manifest.id == package.manifest.id }) == updating else { throw fail("package_conflict") }
                if case .offer(let id) = supply { try apply(.storeOffer(id)) } else { try apply(.storePackage(package)) }; sources[operation.id] = package.manifest.id; ids[operation.id] = package.manifest.id
            case .sourceRemove(let id):
                guard next.sourcePackages.contains(where: { $0.manifest.id == id }) else { throw fail("explicit_policy_required") }
                try apply(.removePackage(id: id))
            case .gesture(let reference, let id, let destination, let placement):
                guard profile == nil else { throw fail("unexpected_profile") }
                let package = try source(reference)
                guard let definition = package.gestures.first(where: { $0.reference.gestureID == id }) else { throw fail("gesture_not_found") }
                try apply(.applyGesture(reference: definition.reference, destination: destination, placement: placement))
            case .configuration(let reference, let id, let parts, let destination):
                guard profile == nil else { throw fail("unexpected_profile") }
                let package = try source(reference)
                guard let configuration = package.configurations.first(where: { $0.id == id }) else { throw fail("configuration_not_found") }
                let allowed = Set(configuration.edges.map { $0.region.rawValue }).union(configuration.dialGesture == nil ? [] : ["dial"])
                guard !parts.isEmpty, Set(parts.keys).isSubset(of: allowed) else { throw fail("explicit_policy_required") }
                try apply(.configuration(id: package.applicationID(for: configuration), choices: .init(edges: Set(configuration.edges.map(\.region).filter { parts[$0.rawValue] == true }), dial: parts["dial"] == true, destination: destination), paths: [:]))
            case .edge(let edge, let edit): try apply(edit.command(profileID: profileID(), edge: edge))
            case .customize(let edge): try apply(.customize(profileID: profileID(), edge: edge))
            case .structure(let edge, let value, let replacing): try apply(.structure(profileID: profileID(), edge: edge, value: value, replacing: replacing))
            case .tune(let edge, let parameters, let trigger, let mapping, let presentation):
                var target = GestureControlTarget(profileID: try profileID(), edge: edge.rawValue, preview: true)
                target.parameters = parameters; target.trigger = trigger; target.valueMapping = mapping; target.presentation = presentation
                for command in try GestureConfigurationService.commands(target, in: next) { try apply(command) }
            case .dialEnabled(let enabled): try apply(.dialEnabled(profileID: profileID(), enabled: enabled))
            case .dialReset: try apply(.dial(profileID: profileID(), mutation: .restoreInheritance))
            case .dialHaptic(let value): try apply(.dial(profileID: profileID(), mutation: .haptic(value)))
            case .dialReorder(let order):
                guard let value = next.profiles.first(where: { $0.id == profile }), Set(order).count == order.count,
                      Set(order) == Set(next.dialConfiguration(for: value).actionIDs) else { throw fail("invalid_dial_order") }
                try apply(.dial(profileID: profileID(), mutation: .reorder(order)))
            case .dialRemove(let id): try apply(.dial(profileID: profileID(), mutation: .remove(id)))
            case .dialSet(let actions):
                guard actions.count <= 5 else { throw fail("invalid_dial") }
                try apply(.dialClear(profileID: profileID()))
                for value in actions { try place(value, at: .init(profileID: profileID(), region: nil, slot: .dial(nil))) }
            case .dialInsert(let value, let before):
                let id = try profileID(); try place(value, at: .init(profileID: id, region: nil, slot: .dial(nil)))
                if let before {
                    guard let profile = next.profiles.first(where: { $0.id == id }) else { throw fail("profile_not_found") }
                    var dial = next.dialConfiguration(for: profile)
                    guard let last = dial.actionIDs.last, let position = dial.actionIDs.firstIndex(of: before), before != last else { throw fail("dial_item_not_found") }
                    dial.actionIDs.removeLast(); dial.actionIDs.insert(last, at: position)
                    try apply(.dial(profileID: id, mutation: .reorder(dial.actionIDs)))
                }
            case .place(let slot, let value, let replacing):
                let destination = try placement(slot)
                guard next.placedAction(destination) == nil || replacing else { throw fail("explicit_policy_required") }
                try place(value, at: destination)
            case .remove(let slot): try apply(.placeAction(action: nil, placement: placement(slot), prepared: nil, package: nil, operationID: nil))
            case .presetSave(let name, let selection):
                let value = try action(selection).0, id = allocateID()
                try apply(.presetSave(.init(id: id, name: name, action: value), replacing: false)); ids[operation.id] = id
            case .presetRename(let id, let name):
                guard next.savedActionPresets.contains(where: { $0.id == id }) else { throw fail("preset_not_found") }
                try apply(.presetRename(id: id, name: name))
            case .presetRemove(let id):
                guard next.savedActionPresets.contains(where: { $0.id == id }) else { throw fail("preset_not_found") }
                try apply(.presetRemove(id: id))
            }
            if ids[operation.id] == nil { ids[operation.id] = profile ?? operation.id }
            } catch {
                let diagnostic = error as? ConfigurationControlDiagnostic
                let source = error as? ExtensionDiagnostic
                let path = diagnostic?.path ?? source?.path ?? ""
                throw ConfigurationControlDiagnostic(code: diagnostic?.code ?? source?.code ?? "invalid_operation",
                    path: "/operations/" + operation.id + (path.isEmpty ? "" : (path.hasPrefix("/") ? path : "/" + path)),
                    message: diagnostic?.message ?? source?.message ?? error.localizedDescription)
            }
        }
        return try prepared(next, previous: previous, resolvedIDs: ids)
    }
}
