import Foundation

// Private native IPC contract. Portable configuration schemas remain unchanged.
enum SettingsUpdateCommand: Codable { case check, automatic(Bool), beta(Bool) }
enum SettingsLoginItemCommand: Codable { case setEnabled(Bool), openSystemSettings }
enum SettingsLoginItemStatus: String, Codable { case disabled, enabled, requiresApproval, unavailable }

enum SettingsCommand: Codable {
    case snapshot(revision: String?)
    case writeResult(UUID)
    case configurationOperations([GestureConfigurationCommand], revision: String?)
    case prepareConfiguration([GestureConfigurationCommand], revision: String)
    case confirmConfiguration(UUID)
    case reloadConfiguration(diskRevision: String)
    case prepareRecovery(data: Data?, diskRevision: String, revision: String)
    case preference(AppPreference, PreferenceValue)
    case readiness(ReadinessCommand)
    case update(SettingsUpdateCommand)
    case loginItem(SettingsLoginItemCommand)
    case subscribe(token: UUID, profileID: String), unsubscribe(UUID), updateTouch(token: UUID, profileID: String)
    case shortcutTest(ShortcutSpec)
}
struct SettingsServiceRequest: Codable {
    static let currentProtocolVersion = 12
    var protocolVersion = Self.currentProtocolVersion
    var id = UUID()
    var deadline = Date().addingTimeInterval(10)
    var helperIdentity: InstalledBuildIdentity = .current()
    let command: SettingsCommand
    init(_ command: SettingsCommand) { self.command = command }
    private enum CodingKeys: String, CodingKey { case protocolVersion, id, deadline, command, helperIdentity }
    init(from decoder: Decoder) throws {
        try checkNativeFields(decoder, ["protocolVersion", "id", "deadline", "command", "helperIdentity"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard try c.decode(Int.self, forKey: .protocolVersion) == Self.currentProtocolVersion else { throw ConfigurationOperationError.invalidFormat }
        id = try c.decode(UUID.self, forKey: .id)
        deadline = try c.decode(Date.self, forKey: .deadline)
        command = try c.decode(SettingsCommand.self, forKey: .command)
        helperIdentity = try c.decode(InstalledBuildIdentity.self, forKey: .helperIdentity)
    }
}

struct SettingsUpdateSnapshot: Codable {
    var version: String
    var configured: Bool
    var canCheck: Bool
    var automatic: Bool
    var beta: Bool
}

struct SettingsEntrySnapshot: Codable {
    var route: String
    var recoveryPresented: Bool
    var status: AppReadinessSnapshot
    var kind: OnboardingPlan.Kind
    var step: OnboardingPlan.Step
    var touchConfirmed: Bool
    var message: String?
}

struct SettingsRuntimeSnapshot: Codable {
    var sequence: UInt64 = 0
    var hostIdentity: InstalledBuildIdentity = .unavailable
    var helperIdentity: InstalledBuildIdentity = .unavailable
    var configuration: Data?
    var revision: String?
    var loadError: String?
    var preferences: [String: PreferenceValue]
    var entry: SettingsEntrySnapshot
    var touchAvailable: Bool
    var updates: SettingsUpdateSnapshot
    var loginItem: SettingsLoginItemStatus = .unavailable
    var shortcutTargetName: String? = nil
    var recoveryRevision: String? = nil
    var recoveryBackupDirectory: String? = nil
}

struct SettingsServiceReply: Codable {
    var id: UUID
    var snapshot: SettingsRuntimeSnapshot?
    var failure: String?
    var shortcutTestResult: ShortcutTestResult? = nil
    var review: ConfigurationReview? = nil
    var outcome: ConfigurationWriteOutcome? = nil
}

struct SettingsTouchDelivery: Codable {
    var token: UUID
    var snapshot: TrackpadObservationSnapshot
}

struct SettingsServiceEvent: Codable {
    var authorPackagePath: String? = nil
    var open = false
    var touches: [SettingsTouchDelivery] = []
}

/// A stalled helper holds at most one in-flight batch plus one latest frame per token.
/// Removing a subscription drops its queued frame; acknowledgements never replay history.
final class SettingsLatestFrames {
    private let lock = NSLock()
    private var active: Set<UUID> = []
    private var latest: [UUID: TrackpadObservationSnapshot] = [:]
    private var inFlight = false
    func register(_ token: UUID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard active.count < 8, !active.contains(token) else { return false }
        active.insert(token); return true
    }
    func offer(_ frame: TrackpadObservationSnapshot, token: UUID) {
        lock.lock(); defer { lock.unlock() }
        if active.contains(token) { latest[token] = frame }
    }
    func remove(_ token: UUID) {
        lock.lock(); defer { lock.unlock() }
        active.remove(token); latest.removeValue(forKey: token)
    }
    func take() -> [SettingsTouchDelivery] {
        lock.lock(); defer { lock.unlock() }
        guard !inFlight, !latest.isEmpty else { return [] }
        inFlight = true
        let values = latest.map { SettingsTouchDelivery(token: $0.key, snapshot: $0.value) }
        latest.removeAll(keepingCapacity: true)
        return values
    }
    func acknowledge() { lock.lock(); inFlight = false; lock.unlock() }
    func clear() {
        lock.lock(); defer { lock.unlock() }
        active.removeAll(); latest.removeAll(); inFlight = false
    }
}

/// A lost write response is not proof that persistence failed. Never retry it as
/// another write; IPC 3 can only reconcile the authoritative snapshot.
struct SettingsWriteOutcomeUnknown: Error {
    let requestID: UUID
}
