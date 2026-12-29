import AppKit
import SpiraExtensionKit
import Security
import ServiceManagement

/// Lives exclusively in the main application's composition. IPC never owns input or persistence.
@MainActor final class SettingsServiceOwner: NSObject {
    private var listener: SettingsSocketListener?
    let store: ConfigurationStore
    let readiness: AppReadinessCoordinator
    let updates: AppUpdateService
    let transport: () -> TrackpadObservationTransport
    let shortcutTesting: ShortcutTestService
    let defaults: UserDefaults
    let helperIdentifier: String
    let preferencesChanged: () -> Void
    private let loginItem: SMAppService?
    var permittedPID: pid_t = 0 {
        didSet { if let pending = pendingPeer { pendingPeer = nil; accept(pending) } }
    }
    private var pendingPeer: SettingsSocketPeer?
    private var connection: SettingsSocketPeer?
    private var subscriptions: [UUID: UUID] = [:]
    private let frames = SettingsLatestFrames()
    private var frameTimer: Timer?
    private var epoch = UUID()
    private var showing = false
    private var authorImportPaths: [String] = []
    private var commands = SettingsCommandQueue()
    private var admission: SettingsRequestAdmission?
    private var incoming: Task<Void, Never>?
    private var snapshotSequence: UInt64 = 0
    private var reviewOwner: String { "settings/" + epoch.uuidString }

    init(store: ConfigurationStore, readiness: AppReadinessCoordinator, updates: AppUpdateService,
         transport: @escaping () -> TrackpadObservationTransport, preferencesChanged: @escaping () -> Void,
         defaults: UserDefaults = PreferenceStore.liveDefaults, shortcutTesting: ShortcutTestService? = nil,
         helperIdentifier: String = "tw.com.prizm.spira.settings", loginItem: SMAppService? = nil) {
        self.shortcutTesting = shortcutTesting ?? .init()
        self.store = store; self.readiness = readiness; self.updates = updates
        self.transport = transport; self.preferencesChanged = preferencesChanged
        self.defaults = defaults; self.helperIdentifier = helperIdentifier
        self.loginItem = loginItem
        super.init()
    }
    func start(endpoint: URL) throws {
        listener = try SettingsSocketListener(url: endpoint) { [weak self, helperIdentifier] candidate in
            guard Self.validSignature(candidate.processIdentifier, identifier: helperIdentifier) else { candidate.invalidate(); return }
            Task { @MainActor in
                guard let self else { candidate.invalidate(); return }
                if self.permittedPID == 0, self.pendingPeer == nil { self.pendingPeer = candidate }
                else { self.accept(candidate) }
            }
        }
    }
    private func accept(_ candidate: SettingsSocketPeer) {
        guard candidate.processIdentifier == permittedPID, permittedPID > 0, connection == nil else { candidate.invalidate(); return }
        let current = epoch
        candidate.invalidationHandler = { [weak self] in
            Task { @MainActor in if self?.epoch == current { self?.disconnect() } }
        }
        let admission = SettingsRequestAdmission()
        self.admission = admission
        let (stream, input) = AsyncStream<SettingsServiceRequest>.makeStream()
        incoming = Task { @MainActor [weak self, weak candidate] in
            for await request in stream {
                guard !Task.isCancelled, let self, let candidate, self.connection === candidate else { break }
                self.perform(request, from: candidate, admission: admission)
            }
        }
        candidate.onMessage = { [weak self, weak candidate] kind, data in
            guard let candidate else { return }
            if kind == .cancel {
                guard let id = try? JSONDecoder().decode(UUID.self, from: data) else { candidate.invalidate(); return }
                if admission.cancel(id) {
                    Task { @MainActor in
                        guard self?.connection === candidate else { return }
                        self?.commands.cancel(id)
                    }
                }
                return
            }
            guard kind == .request, data.count <= 6_000_000,
                  let request = try? JSONDecoder().decode(SettingsServiceRequest.self, from: data) else { candidate.invalidate(); return }
            let replayable: Bool
            switch request.command {
            case .configurationOperations, .confirmConfiguration: replayable = true
            default: replayable = false
            }
            guard admission.register(request.id, replayable: replayable) else { candidate.invalidate(); return }
            input.yield(request)
        }
        let invalidated = candidate.invalidationHandler
        candidate.invalidationHandler = { admission.clear(); input.finish(); invalidated?() }
        connection = candidate; candidate.resume()
        deliverAuthorImports()
    }
    private nonisolated static func validSignature(_ pid: pid_t, identifier: String) -> Bool {
        var own: SecCode?, guest: SecCode?, ownStatic: SecStaticCode?, info: CFDictionary?, requirement: SecRequirement?
        guard SecCodeCopySelf([], &own) == errSecSuccess, let own,
              SecCodeCopyStaticCode(own, [], &ownStatic) == errSecSuccess, let ownStatic,
              SecCodeCopySigningInformation(ownStatic, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let values = info as? [String: Any], let team = values[kSecCodeInfoTeamIdentifier as String] as? String,
              team.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil,
              identifier.range(of: "^[A-Za-z0-9.-]+$", options: .regularExpression) != nil,
              SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributePid as String: pid] as CFDictionary, [], &guest) == errSecSuccess,
              let guest else { return false }
        let rule = #"identifier "\#(identifier)" and anchor apple generic and certificate leaf[subject.OU] = "\#(team)""#
        guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess, let requirement else { return false }
        return SecCodeCheckValidity(guest, [], requirement) == errSecSuccess
    }
    private func perform(_ request: SettingsServiceRequest, from peer: SettingsSocketPeer, admission: SettingsRequestAdmission) {
        let capturedEpoch = epoch
        guard let gate = admission.gate(request.id) else { return }
        let reply: (SettingsServiceReply) -> Void = { value in
            admission.complete(request.id)
            do { try peer.send(.reply, JSONEncoder().encode(value)) } catch { peer.invalidate() }
        }
        // Cancellation can arrive before the ordered consumer reaches this request.
        guard admission.valid(request.id), peer.isActive, connection === peer else {
            reply(.init(id: request.id, failure: CancellationError().localizedDescription)); return
        }
        commands.enqueue(request.id, command: request.command, deadline: request.deadline, operation: { [weak self] in
            let valid = { [weak self] in
                !Task.isCancelled && admission.valid(request.id) && self?.epoch == capturedEpoch &&
                    self?.connection === peer && peer.isActive && self?.permittedPID == peer.processIdentifier &&
                    request.deadline > Date() && request.deadline.timeIntervalSinceNow <= 65
            }
            do {
                guard valid() else { throw CancellationError() }
                let shortcutResult: ShortcutTestResult?
                var review: ConfigurationReview?
                var committedRevision: String?
                if case .shortcutTest(let shortcut) = request.command {
                    guard let service = self?.shortcutTesting else { throw SettingsConnectionError.unavailable }
                    shortcutResult = await service.test(shortcut, valid: valid)
                } else {
                    guard let owner = self else { throw SettingsConnectionError.unavailable }
                    review = try owner.handle(request.command, requestID: request.id, gate: gate, valid: valid, committedRevision: &committedRevision); shortcutResult = nil
                }
                guard gate.hasBegun || valid(), let self else { throw CancellationError() }
                let revision: String?
                switch request.command {
                case .snapshot(let known): revision = known
                case .prepareConfiguration(_, let known), .prepareRecovery(_, _, let known): revision = known
                default: revision = nil
                }
                let outcomeID: UUID
                if case .writeResult(let id) = request.command { outcomeID = id } else { outcomeID = request.id }
                let outcome = self.store.configurationEngine.outcome(outcomeID, owner: self.reviewOwner)
                // Publication is already known. A failed presentation read cannot
                // turn that write into a retryable failure on the old Settings wire.
                if case .writeResult = request.command {
                    reply(.init(id: request.id, snapshot: try? self.snapshot(knownRevision: revision, helperIdentity: request.helperIdentity), outcome: outcome))
                } else if let committedRevision {
                    let presentation = try? self.snapshot(knownRevision: revision, helperIdentity: request.helperIdentity)
                    reply(.init(id: request.id, snapshot: presentation, shortcutTestResult: shortcutResult,
                                review: review, outcome: outcome))
                } else {
                    reply(.init(id: request.id, snapshot: try self.snapshot(knownRevision: revision, helperIdentity: request.helperIdentity),
                                shortcutTestResult: shortcutResult, review: review, outcome: outcome))
                }
            } catch {
                let retained = self?.store.configurationEngine.outcome(request.id, owner: self?.reviewOwner ?? "")
                reply(.init(id: request.id, failure: error.localizedDescription,
                    outcome: retained?.status == .unavailable || retained == nil ? ConfigurationEngine.notCommitted(error) : retained))
            }
        }, rejected: { reply(.init(id: request.id, failure: $0.localizedDescription, outcome: ConfigurationEngine.notCommitted($0))) })
    }
    private func snapshot(knownRevision: String?, helperIdentity: InstalledBuildIdentity) throws -> SettingsRuntimeSnapshot {
        snapshotSequence &+= 1
        let config = try store.read()
        return .init(sequence: snapshotSequence, hostIdentity: .current(), helperIdentity: helperIdentity, configuration: knownRevision == config.revision ? nil : config.data,
            revision: config.revision, loadError: config.loadError?.localizedDescription, preferences: SettingsPreferenceContract.snapshot(defaults),
            entry: readiness.presentationSnapshot, touchAvailable: transport().available,
            updates: .init(version: updates.installedVersion, configured: updates.isConfigured, canCheck: updates.canCheckForUpdates,
                automatic: updates.automaticallyChecksForUpdates, beta: updates.includesBetaUpdates),
            loginItem: loginItemStatus,
            shortcutTargetName: shortcutTesting.targetName,
            recoveryRevision: config.loadError == nil ? nil : (try? store.recoveryRevision()),
            recoveryBackupDirectory: config.loadError == nil ? nil : store.recoveryBackupDirectory.path)
    }
    private func handle(_ command: SettingsCommand, requestID: UUID, gate: ConfigurationCommitGate, valid: @escaping () -> Bool, committedRevision: inout String?) throws -> ConfigurationReview? {
        guard valid() else { throw CancellationError() }
        switch command {
        case .shortcutTest: throw SettingsConnectionError.unavailable
        case .snapshot, .writeResult: break
        case .configurationOperations(let operations, let revision):
            defer { readiness.receiveConfigurationState() }
            guard let revision else { throw SettingsConnectionError.stale }
            let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
            let hash = ConfigurationSnapshot.revision(for: try encoder.encode(command))
            committedRevision = try store.configurationEngine.writeRequest(id: requestID, owner: reviewOwner, hash: hash,
                prepare: { try self.store.configurationEngine.prepare(operations, revision: revision) },
                write: { try self.store.configurationEngine.commit($0, gate: gate, valid: valid) }).snapshot.revision
        case .prepareConfiguration(let operations, let revision):
            let prepared = try store.configurationEngine.prepare(operations, revision: revision)
            guard valid() else { throw CancellationError() }
            store.configurationEngine.discard(owner: reviewOwner)
            return try store.configurationEngine.retain(prepared, owner: reviewOwner)
        case .confirmConfiguration(let handle):
            defer { readiness.receiveConfigurationState() }
            let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
            let hash = ConfigurationSnapshot.revision(for: try encoder.encode(command))
            committedRevision = try store.configurationEngine.writeRequest(id: requestID, owner: reviewOwner, hash: hash,
                prepare: {
                    guard let review = self.store.configurationEngine.review(handle, owner: self.reviewOwner) else { throw ConfigurationStorageError.conflict }
                    return review.prepared
                }, write: { _ in try self.store.configurationEngine.confirm(handle, owner: self.reviewOwner, gate: gate, valid: valid) }).snapshot.revision
        case .reloadConfiguration(let diskRevision):
            guard valid() else { throw CancellationError() }
            try gate.begin(); defer { gate.finish() }
            try store.configurationEngine.reload(expectedDiskRevision: diskRevision)
            readiness.refresh()
        case .prepareRecovery(let data, let diskRevision, let revision):
            let snapshot = try store.read()
            guard snapshot.loadError != nil, snapshot.revision == revision, try store.recoveryRevision() == diskRevision else { throw SettingsConnectionError.stale }
            let candidate = try data.map(ConfigurationRecovery.candidate) ?? SpiraConfiguration.demo
            try ConfigurationEngine.validate(candidate, previous: snapshot.configuration)
            let prepared = try ConfigurationPlanner.prepared(candidate, previous: snapshot.configuration)
            guard valid() else { throw CancellationError() }
            store.configurationEngine.discard(owner: reviewOwner)
            return try store.configurationEngine.retain(prepared, owner: reviewOwner, recoveryDisk: diskRevision)
        case .preference(let preference, let value):
            try SettingsPreferenceContract.write(value, key: preference.key, store: defaults); preferencesChanged()
        case .readiness(let command): readiness.handle(command)
        case .update(let command):
            switch command {
            case .check: updates.checkForUpdates()
            case .automatic(let enabled): updates.automaticallyChecksForUpdates = enabled
            case .beta(let enabled): updates.includesBetaUpdates = enabled
            }
        case .loginItem(let command):
            try gate.begin(); defer { gate.finish() }
            try handleLoginItem(command)
        case .subscribe(let token, let profileID):
            guard frames.register(token) else { throw SettingsConnectionError.unavailable }
            let config: TrackpadObservationConfiguration
            do { config = try touchConfiguration(profileID) } catch { frames.remove(token); throw error }
            guard let live = transport().observe(config, { [frames] in frames.offer($0, token: token) }) else {
                frames.remove(token); throw SettingsConnectionError.unavailable
            }
            subscriptions[token] = live
            if frameTimer == nil {
                frameTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
                    Task { @MainActor in self?.flushFrames() }
                }
            }
        case .unsubscribe(let token): remove(token)
        case .updateTouch(let token, let profileID):
            guard let live = subscriptions[token] else { throw SettingsConnectionError.unavailable }
            transport().update(live, try touchConfiguration(profileID))
        }
        return nil
    }

    private var loginItemStatus: SettingsLoginItemStatus {
        SettingsLoginItemStatus(mainAppStatus: loginItem?.status)
    }

    private func handleLoginItem(_ command: SettingsLoginItemCommand) throws {
        let status = loginItemStatus
        guard let loginItem, status != .unavailable else { throw SettingsConnectionError.unavailable }
        switch command {
        case .setEnabled(true):
            if status == .disabled { try loginItem.register() }
        case .setEnabled(false):
            if status != .disabled { try loginItem.unregister() }
        case .openSystemSettings:
            SMAppService.openSystemSettingsLoginItems()
        }
    }
    private func touchConfiguration(_ profileID: String) throws -> TrackpadObservationConfiguration {
        let config = store.snapshot()
        guard let profile = config.profiles.first(where: { $0.id == profileID }) else { throw SettingsConnectionError.stale }
        return config.observationConfiguration(for: profile)
    }
    func requestAuthorImport(_ path: String) {
        authorImportPaths.append(path)
        deliverAuthorImports()
    }
    private func deliverAuthorImports() {
        guard let sink = connection else { return }
        for path in authorImportPaths {
            guard let data = try? JSONEncoder().encode(SettingsServiceEvent(authorPackagePath: path)) else { continue }
            sink.deliver(data) {}
        }
        authorImportPaths.removeAll()
    }
    func show() {
        guard !showing, let sink = connection,
              let data = try? JSONEncoder().encode(SettingsServiceEvent(open: true)) else { return }
        showing = true; let current = epoch
        sink.deliver(data) { [weak self] in Task { @MainActor in if self?.epoch == current { self?.showing = false } } }
    }
    private func flushFrames() {
        guard let sink = connection else { return }
        let values = frames.take(); guard !values.isEmpty else { return }
        guard let data = try? JSONEncoder().encode(SettingsServiceEvent(touches: values)) else { frames.acknowledge(); return }
        let current = epoch
        sink.deliver(data) { [weak self] in Task { @MainActor in if self?.epoch == current { self?.frames.acknowledge() } } }
    }
    private func remove(_ token: UUID) {
        frames.remove(token)
        if let live = subscriptions.removeValue(forKey: token) { transport().stop(live) }
        if subscriptions.isEmpty { frameTimer?.invalidate(); frameTimer = nil }
    }
    func disconnect() {
        guard connection != nil else { return }
        store.configurationEngine.discard(owner: reviewOwner)
        epoch = UUID(); showing = false
        commands.close(); commands = SettingsCommandQueue()
        admission?.clear(); admission = nil
        incoming?.cancel(); incoming = nil
        Array(subscriptions.keys).forEach { remove($0) }; frames.clear()
        frameTimer?.invalidate(); frameTimer = nil
        let old = connection; connection = nil; old?.invalidate();
        readiness.dismissPermissionRecovery()
    }
    func stop() { pendingPeer?.invalidate(); pendingPeer = nil; permittedPID = 0; disconnect(); listener?.stop(); listener = nil }
}
