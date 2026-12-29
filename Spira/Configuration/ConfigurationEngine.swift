import Foundation
import SpiraExtensionKit
import SpiraExtensionIO

/// Host-only configuration authority. Transports retain their separate authentication.
final class ConfigurationEngine {
    unowned let store: ConfigurationStore
    private struct Retained { let review: ConfigurationReview; let owner: String; let expires: Date; let recoveryDisk: String? }
    private var reviews: [UUID: Retained] = [:]
    struct WriteReceipt {
        let prepared: PreparedConfiguration
        let snapshot: ConfigurationSnapshot
        // Immutable transport presentation, encoded before publication. It is not
        // a writable candidate or an independent outcome authority.
        let presentation: Data?
    }
    enum RequestStatus {
        case inProgress
        case completed(Result<WriteReceipt, Error>)
    }
    private struct RequestKey: Hashable { let owner: String; let id: UUID }
    private struct RequestRecord {
        let hash: String
        var result: Result<WriteReceipt, Error>?
        var finishedAt: Date?
    }
    private var requests: [RequestKey: RequestRecord] = [:]
    private let lock = NSRecursiveLock()
    var now: () -> Date = Date.init
    private let willPersist: () -> Void
    private let didPersist: () -> Void
    init(store: ConfigurationStore, willPersist: @escaping () -> Void = {}, didPersist: @escaping () -> Void = {}) {
        self.store = store; self.willPersist = willPersist; self.didPersist = didPersist
    }

    private func pruneRequests() {
        let cutoff = now().addingTimeInterval(-1800)
        requests = requests.filter { $0.value.finishedAt.map { $0 > cutoff } ?? true }
    }
    func requestStatus(_ id: UUID, owner: String) -> RequestStatus? {
        lock.lock(); defer { lock.unlock() }
        pruneRequests()
        guard let record = requests[.init(owner: owner, id: id)] else { return nil }
        return record.result.map(RequestStatus.completed) ?? .inProgress
    }
    func outcome(_ id: UUID, owner: String) -> ConfigurationWriteOutcome {
        guard let status = requestStatus(id, owner: owner) else { return .init(status: .unavailable) }
        switch status {
        case .inProgress: return .init(status: .inProgress)
        case .completed(.success(let receipt)):
            return .init(status: .committed, beforeRevision: receipt.prepared.baseRevision,
                committedRevision: receipt.snapshot.revision, resolvedIDs: receipt.prepared.resolvedIDs)
        case .completed(.failure(let error)):
            return Self.notCommitted(error)
        }
    }

    static func notCommitted(_ error: Error) -> ConfigurationWriteOutcome {
        if let diagnostic = error as? ConfigurationControlDiagnostic { return .init(status: .notCommitted, diagnostic: diagnostic) }
        let code: String
        if error is CancellationError { code = "cancelled" }
        else if let storage = error as? ConfigurationStorageError {
            switch storage { case .conflict, .externalChange: code = "stale_revision"; default: code = "storage_failure" }
        } else { code = "invalid_operation" }
        return .init(status: .notCommitted, diagnostic: .init(code: code, message: error.localizedDescription))
    }

    func replayRequest(id: UUID, owner: String, hash: String) throws -> WriteReceipt? {
        lock.lock(); defer { lock.unlock() }
        pruneRequests()
        guard let record = requests[.init(owner: owner, id: id)] else { return nil }
        guard record.hash == hash else { throw ConfigurationControlDiagnostic(code: "request_id_conflict", message: "Request identity already has different input.") }
        guard let result = record.result else { throw ConfigurationControlDiagnostic(code: "in_progress", message: "The original request is still running.") }
        return try result.get()
    }
    /// Reserve one bounded result before work. Only potentially-writing calls use
    /// this path; prepare has only its separately bounded review lifetime.
    func writeRequest(id: UUID, owner: String, hash: String,
                      prepare: () throws -> PreparedConfiguration,
                      presentation: (PreparedConfiguration) throws -> Data? = { _ in nil },
                      write: (PreparedConfiguration) throws -> ConfigurationSnapshot) throws -> WriteReceipt {
        let key = RequestKey(owner: owner, id: id)
        lock.lock()
        pruneRequests()
        if let record = requests[key] {
            lock.unlock()
            guard record.hash == hash else { throw ConfigurationControlDiagnostic(code: "request_id_conflict", message: "Request identity already has different input.") }
            guard let result = record.result else { throw ConfigurationControlDiagnostic(code: "in_progress", message: "The original request is still running.") }
            return try result.get()
        }
        guard requests.keys.filter({ $0.owner == owner }).count < 256 else {
            lock.unlock()
            throw ConfigurationControlDiagnostic(code: "busy", message: "Request result capacity is full.")
        }
        requests[key] = .init(hash: hash)
        lock.unlock()
        let result = Result<WriteReceipt, Error> {
            let prepared = try prepare()
            let projected = try presentation(prepared)
            let snapshot = try write(prepared)
            return .init(prepared: prepared, snapshot: snapshot, presentation: projected)
        }
        lock.lock()
        requests[key]?.result = result
        requests[key]?.finishedAt = now()
        lock.unlock()
        return try result.get()
    }

    static func validate(_ candidate: SpiraConfiguration, previous: SpiraConfiguration) throws {
        try ConfigurationValidator.validate(candidate)
        _ = try ConfigurationSnapshot.encodeForStorage(candidate)
        let added = candidate.actions.filter { action in !previous.actions.contains { $0.configuration == action.configuration } }
            .compactMap { $0.configuration.portableDefinition }
        guard try LocalCommandDependencies.inspect(added).allSatisfy(\.isAvailable) else {
            throw ConfigurationControlDiagnostic(code: "local_dependency_unavailable", message: "A declared local dependency is unavailable.")
        }
    }

    func prepare(_ operations: [GestureConfigurationCommand], revision: String,
                 catalog: ((SpiraConfiguration) throws -> NativeContentCatalog)? = nil) throws -> PreparedConfiguration {
        let snapshot = try store.read()
        guard snapshot.loadError == nil, snapshot.revision == revision else { throw ConfigurationStorageError.conflict }
        let provider = catalog ?? { try NativeContentCatalog(configuration: $0, sources: .app,
            locale: LocalizationContext.locale.identifier, hostVersion: AuthoringCompatibility.minimumHostVersion) }
        let prepared = try ConfigurationPlanner.prepare(operations, in: snapshot.configuration, catalog: provider)
        try Self.validate(prepared.candidate, previous: prepared.previous)
        return prepared
    }

    func prepareBatch(_ operations: [ConfigurationBatchOperation], revision: String, hostVersion: String) throws -> PreparedConfiguration {
        let snapshot = try store.read()
        guard snapshot.loadError == nil, snapshot.revision == revision else { throw ConfigurationStorageError.conflict }
        let prepared = try ConfigurationPlanner.prepareBatch(operations, in: snapshot.configuration,
            hostVersion: hostVersion, offers: NativeContentSources.app.offers,
            catalog: { try NativeContentCatalog(configuration: $0, sources: .app, locale: LocalizationContext.locale.identifier, hostVersion: hostVersion) })
        try Self.validate(prepared.candidate, previous: prepared.previous)
        return prepared
    }

    func retain(_ prepared: PreparedConfiguration, owner: String, recoveryDisk: String? = nil) throws -> ConfigurationReview {
        lock.lock(); defer { lock.unlock() }
        reviews = reviews.filter { $0.value.expires > now() }
        guard reviews.count < 32, reviews.values.filter({ $0.owner == owner }).count < 16 else { throw ConfigurationControlDiagnostic(code: "busy", message: "Review capacity is full.") }
        let review = ConfigurationReview(handle: UUID(), prepared: prepared)
        reviews[review.handle] = .init(review: review, owner: owner, expires: now().addingTimeInterval(600), recoveryDisk: recoveryDisk)
        return review
    }
    func review(_ handle: UUID, owner: String) -> ConfigurationReview? {
        lock.lock(); defer { lock.unlock() }
        guard let value = reviews[handle], value.owner == owner else { return nil }
        guard value.expires > now() else { reviews.removeValue(forKey: handle); return nil }
        return value.review
    }

    func reviewExpiration(_ handle: UUID, owner: String) -> Date? {
        lock.lock(); defer { lock.unlock() }
        guard review(handle, owner: owner) != nil else { return nil }
        return reviews[handle]?.expires
    }
    func discard(owner: String) {
        lock.lock(); defer { lock.unlock() }
        reviews = reviews.filter { $0.value.owner != owner }
    }
    func discard(_ handle: UUID, owner: String) {
        lock.lock(); defer { lock.unlock() }
        if reviews[handle]?.owner == owner { reviews.removeValue(forKey: handle) }
    }
    func confirm(_ handle: UUID, owner: String, gate: ConfigurationCommitGate = .init(), valid: () -> Bool = { true }) throws -> ConfigurationSnapshot {
        lock.lock(); defer { lock.unlock() }
        guard let value = reviews[handle], value.owner == owner else { throw ConfigurationStorageError.conflict }
        guard value.expires > now() else { reviews.removeValue(forKey: handle); throw ConfigurationStorageError.conflict }
        do {
            let result = try commit(value.review.prepared, recoveryDisk: value.recoveryDisk, gate: gate, valid: valid)
            reviews.removeValue(forKey: handle)
            return result
        } catch {
            // Admission cancellation is inert. A begun commit (including storage
            // failure), or stale base, requires a fresh review instead of replay.
            if gate.hasBegun { reviews.removeValue(forKey: handle) }
            else if case .conflict? = error as? ConfigurationStorageError { reviews.removeValue(forKey: handle) }
            throw error
        }
    }
    func commit(_ prepared: PreparedConfiguration, recoveryDisk: String? = nil,
                gate: ConfigurationCommitGate = .init(), valid: () -> Bool = { true }) throws -> ConfigurationSnapshot {
        lock.lock(); defer { lock.unlock() }
        let snapshot = try store.read()
        guard snapshot.revision == prepared.baseRevision, snapshot.configuration == prepared.previous,
              (recoveryDisk != nil ? snapshot.loadError != nil : snapshot.loadError == nil) else { throw ConfigurationStorageError.conflict }
        try Self.validate(prepared.candidate, previous: prepared.previous)
        // All fallible encoding happens before publication. The committed revision
        // belongs to this candidate, never a later read of the live store.
        let committed = try ConfigurationSnapshot(configuration: prepared.candidate, loadError: nil)
        guard valid() else { gate.cancel(); throw CancellationError() }
        try gate.begin()
        defer { gate.finish() }
        willPersist()
        defer { didPersist() }
        if let recoveryDisk { try store.recover(prepared.candidate, expectedDiskRevision: recoveryDisk) }
        else { try store.commit(prepared.candidate, previous: prepared.previous) }
        return committed
    }
    func perform(_ operations: [GestureConfigurationCommand], revision: String,
                 gate: ConfigurationCommitGate = .init(), valid: () -> Bool = { true }) throws -> ConfigurationSnapshot {
        guard valid() else { throw CancellationError() }
        return try commit(prepare(operations, revision: revision), gate: gate, valid: valid)
    }
    func reload(expectedDiskRevision: String) throws {
        guard try store.recoveryRevision() == expectedDiskRevision else { throw ConfigurationStorageError.conflict }
        willPersist()
        defer { didPersist() }
        try store.reload(expectedDiskRevision: expectedDiskRevision)
    }
}
