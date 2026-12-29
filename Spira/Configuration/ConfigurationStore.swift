import Foundation
import Darwin
import CoreFoundation

final class ConfigurationStore {
    static let shared = ConfigurationStore(fileURL: PreferenceStore.acceptanceRoot?.appendingPathComponent("config.json"))
    static let inputWillChange = Notification.Name("Spira.configurationInputWillChange")
    static let inputDidChange = Notification.Name("Spira.configurationInputDidChange")
    lazy var configurationEngine = ConfigurationEngine(store: self,
        willPersist: { [weak self] in NotificationCenter.default.post(name: Self.inputWillChange, object: self) },
        didPersist: { [weak self] in NotificationCenter.default.post(name: Self.inputDidChange, object: self) })
    let fileURL: URL
    private(set) var createdInitialConfiguration = false
    private let lock = NSLock()
    private var stored: SpiraConfiguration = .demo
    private var storedError: ConfigurationStorageError?
    // The exact bytes last accepted from disk, not a re-encoded approximation.
    private var acceptedData: Data?
    private var hasObservedSource = false
    var loadError: ConfigurationStorageError? {
        lock.lock(); defer { lock.unlock() }
        return storedError
    }

    init(fileURL: URL? = nil) {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.fileURL = fileURL ?? root.appendingPathComponent("Spira/config.json")
        do {
            if let data = try diskData() {
                hasObservedSource = true
                stored = try decode(data)
                acceptedData = data
            } else {
                do {
                    acceptedData = try persist(stored)
                    createdInitialConfiguration = true
                }
                catch { storedError = .saveFailed(error) }
            }
        } catch { hasObservedSource = true; storedError = .loadFailed(error) }
    }

    func snapshot() -> SpiraConfiguration {
        lock.lock(); defer { lock.unlock() }
        return stored
    }

    func read() throws -> ConfigurationSnapshot {
        lock.lock(); defer { lock.unlock() }
        return try ConfigurationSnapshot(configuration: stored, loadError: storedError)
    }

    func commit(_ candidate: SpiraConfiguration, previous: SpiraConfiguration) throws {
        try ConfigurationValidator.validate(candidate)
        lock.lock(); defer { lock.unlock() }
        // A fallback is display-only. Ordinary edits cannot repair a failed load.
        if let storedError {
            switch storedError {
            case .saveFailed: break // A failed first write can be retried if disk is still absent.
            case .loadFailed, .externalChange, .conflict, .documentTooLarge: throw storedError
            }
        }
        guard stored == previous else { throw ConfigurationStorageError.conflict }
        do {
            try verifyDiskState()
            if candidate == stored, storedError == nil { return }
            if let acceptedData { try backup(acceptedData) }
            // Backups can take time; check again before replacing the source.
            try verifyDiskState()
            let data = try persist(candidate)
            stored = candidate; acceptedData = data; storedError = nil
            pruneBackups()
        } catch let error as ConfigurationStorageError { throw error }
        catch { throw ConfigurationStorageError.saveFailed(error) }
    }

    private func verifyDiskState() throws {
        let data: Data?
        do { data = try diskData() }
        catch {
            storedError = .loadFailed(error)
            throw ConfigurationStorageError.saveFailed(error)
        }
        guard data == acceptedData else {
            storedError = .externalChange
            throw ConfigurationStorageError.conflict
        }
    }

    /// A token for a particular on-disk recovery source. Unreadable data has no token.
    func recoveryRevision() throws -> String {
        lock.lock(); defer { lock.unlock() }
        return try diskData().map(ConfigurationSnapshot.revision) ?? "missing"
    }

    /// Explicit user retry: accept only a fully validated existing file.
    func reload(expectedDiskRevision: String? = nil) throws {
        lock.lock(); defer { lock.unlock() }
        do {
            guard let data = try diskData() else { throw CocoaError(.fileReadNoSuchFile) }
            if let expectedDiskRevision, ConfigurationSnapshot.revision(for: data) != expectedDiskRevision { throw ConfigurationStorageError.conflict }
            let candidate = try decode(data)
            stored = candidate; acceptedData = data; storedError = nil
        } catch {
            storedError = .loadFailed(error)
            throw ConfigurationStorageError.loadFailed(error)
        }
    }

    /// Explicit recovery, after review. Preserve the rejected raw bytes before replacement.
    func recover(_ candidate: SpiraConfiguration, expectedDiskRevision: String) throws {
        try ConfigurationValidator.validate(candidate)
        let data = try ConfigurationSnapshot.encodeForStorage(candidate)
        lock.lock(); defer { lock.unlock() }
        do {
            let source = try diskData()
            guard (source.map(ConfigurationSnapshot.revision) ?? "missing") == expectedDiskRevision else {
                throw ConfigurationStorageError.conflict
            }
            if let source { try preserveRecovery(source) }
            else if acceptedData != nil || hasObservedSource { throw ConfigurationStorageError.conflict }
            guard try diskData() == source else { throw ConfigurationStorageError.conflict }
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try writePrivate(data, to: fileURL)
            stored = candidate; acceptedData = data; storedError = nil
        } catch ConfigurationStorageError.conflict { throw ConfigurationStorageError.conflict }
        catch { throw ConfigurationStorageError.saveFailed(error) }
    }


    var recoveryBackupDirectory: URL { backupDirectory }

    private func decode(_ data: Data) throws -> SpiraConfiguration {
        try ConfigurationRecovery.candidate(data)
    }

    private func diskData() throws -> Data? {
        do { return try Data(contentsOf: fileURL) }
        catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
            return nil
        }
    }

    private var backupDirectory: URL {
        fileURL.deletingLastPathComponent().appendingPathComponent(fileURL.lastPathComponent + ".backups", isDirectory: true)
    }

    private func backup(_ data: Data) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: backupDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let name = "previous-" + String(Date().timeIntervalSince1970) + "-" + UUID().uuidString + ".json"
        try writePrivate(data, to: backupDirectory.appendingPathComponent(name))
    }

    struct RecoveryMetadata: Codable, Equatable {
        struct Preserver: Codable, Equatable {
            let kind: String
            let bundleIdentifier: String
            let version: String
            let build: String
        }
        let rawFileName: String
        let byteCount: Int
        let sha256: String
        let preservedAt: String
        let preservedBy: Preserver
        let observedSchemaVersion: String
        let formatInformationSource: String
        let originalAppVersion: String
        let originalAppVersionSource: String
    }
#if DEBUG
    /// Fault injection at the existing recovery boundary; never used by product composition.
    var recoveryRawWrittenHook: ((URL, URL) throws -> Void)?
    var recoveryVerificationHook: ((URL, URL) throws -> Void)?
#endif

    private func preserveRecovery(_ data: Data) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: backupDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let basename = "recovery-" + String(Date().timeIntervalSince1970) + "-" + UUID().uuidString
        let raw = backupDirectory.appendingPathComponent(basename + ".json")
        let sidecar = backupDirectory.appendingPathComponent(basename + ".metadata.json")
        let observed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let marker = observed?["schemaVersion"].flatMap { value -> String? in
            guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
            return number.stringValue
        }
        let bundle = Bundle.main
        let metadata = RecoveryMetadata(rawFileName: raw.lastPathComponent, byteCount: data.count,
            sha256: ConfigurationSnapshot.revision(for: data), preservedAt: ISO8601DateFormatter().string(from: Date()),
            preservedBy: .init(kind: "app", bundleIdentifier: bundle.bundleIdentifier ?? "unknown",
                version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown",
                build: bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown"),
            observedSchemaVersion: marker ?? "unknown", formatInformationSource: marker == nil ? "unknown" : "raw.schemaVersion",
            originalAppVersion: "unknown", originalAppVersionSource: "unknown")
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        // A partial pair is retained as evidence of failure, never repaired or treated as complete.
        try writePrivate(data, to: raw)
#if DEBUG
        try recoveryRawWrittenHook?(raw, sidecar)
#endif
        let metadataData = try encoder.encode(metadata)
        try writePrivate(metadataData, to: sidecar)
#if DEBUG
        try recoveryVerificationHook?(raw, sidecar)
#endif
        let verifiedRaw = try Data(contentsOf: raw)
        let verifiedMetadataData = try Data(contentsOf: sidecar)
        let verifiedMetadata = try JSONDecoder().decode(RecoveryMetadata.self, from: verifiedMetadataData)
        guard verifiedRaw == data, verifiedMetadataData == metadataData, verifiedMetadata == metadata,
              verifiedMetadata.rawFileName == raw.lastPathComponent,
              verifiedMetadata.byteCount == verifiedRaw.count,
              verifiedMetadata.sha256 == ConfigurationSnapshot.revision(for: verifiedRaw) else {
            throw CocoaError(.fileReadCorruptFile)
        }
    }

    private func pruneBackups() {
        // Cleanup is best effort after a successful commit; recovery copies are never rotated.
        let files = (try? FileManager.default.contentsOfDirectory(at: backupDirectory, includingPropertiesForKeys: nil)) ?? []
        for url in files.filter({ $0.lastPathComponent.hasPrefix("previous-") }).sorted(by: { $0.lastPathComponent > $1.lastPathComponent }).dropFirst(5) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func writePrivate(_ data: Data, to url: URL) throws {
        let temporary = url.deletingLastPathComponent().appendingPathComponent("." + UUID().uuidString)
        let manager = FileManager.default
        guard manager.createFile(atPath: temporary.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        defer { if manager.fileExists(atPath: temporary.path) { try? manager.removeItem(at: temporary) } }
        let handle = try FileHandle(forWritingTo: temporary)
        do { try handle.write(contentsOf: data); try handle.synchronize(); try handle.close() }
        catch { try? handle.close(); throw error }
        // Permissions are established before the atomic replacement publishes any bytes.
        guard rename(temporary.path, url.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    @discardableResult private func persist(_ configuration: SpiraConfiguration) throws -> Data {
        let data = try ConfigurationSnapshot.encodeForStorage(configuration)
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try writePrivate(data, to: fileURL)
        return data
    }
}

extension ConfigurationStore {
    static func recoveryCandidate(_ data: Data) throws -> SpiraConfiguration { try ConfigurationRecovery.candidate(data) }
}
