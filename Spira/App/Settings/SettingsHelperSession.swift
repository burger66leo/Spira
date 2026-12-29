import AppKit
import Observation
import SwiftUI
import SpiraExtensionKit

@MainActor @Observable final class SettingsHelperSession {
    let helperIdentity = InstalledBuildIdentity.current()
    private(set) var snapshot: SettingsRuntimeSnapshot?
    private(set) var configuration = SpiraConfiguration.demo
    private(set) var error: String?
    private(set) var disconnected = false
    var permissions: OnboardingFeatureModel { readiness.onboarding }
    @ObservationIgnored lazy var readiness = ReadinessMirror(dependencies: .init(
        touchTransport: touchTransport, verificationConfiguration: { [weak self] in
            let config = self?.configuration ?? .demo
            return .init(profileID: config.defaultProfile.id, gestures: config.resolvedGestures(for: nil), dial: config.resolvedDial(for: nil))
        }), send: { [weak self] in self?.send(.init(.readiness($0))) })
    let updates: AppUpdatePresentation
    @ObservationIgnored private let transport: SettingsServiceConnection
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var commands = SettingsCommandQueue()
    @ObservationIgnored private var polling = false
    @ObservationIgnored private var tasks: [UUID: Task<Void, Never>] = [:]
    private struct Subscription {
        let sink: (TrackpadObservationSnapshot) -> Void
        var profileID: String
        var registered = false
    }
    @ObservationIgnored private var callbacks: [UUID: Subscription] = [:]
    @ObservationIgnored private var sink: SettingsHelperEventSink?
    var openWindow: (() -> Void)?
    var authorImportAvailable: (() -> Void)?
    var authorImportPaths: [String] = []
    var refreshModels: (() -> Void)?

    init(endpoint: URL, ownerPID: pid_t, updates: AppUpdatePresentation? = nil) async throws {
        self.updates = updates ?? AppUpdatePresentation()
        transport = try SettingsServiceConnection(endpoint: endpoint, expectedOwnerPID: ownerPID)
        let sink = SettingsHelperEventSink(); self.sink = sink; sink.session = self
        transport.connection.onEvent = { [weak sink] data, reply in
            if let sink { sink.deliver(data, reply: reply) } else { reply() }
        }
        transport.onDisconnect = { [weak self] in Task { @MainActor in self?.ownerLost() } }
        transport.connection.resume()
        do { try await command(.init(.snapshot(revision: nil))) }
        catch { transport.close(); throw error }
        self.updates.remoteAction = { [weak self] command in self?.send(.init(.update(command))) }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.launch { [weak self] in await self?.poll() }
        }
    }
    private func receive(_ value: SettingsRuntimeSnapshot) throws {
        guard !disconnected, value.sequence > (snapshot?.sequence ?? 0) else { return }
        if let data = value.configuration { configuration = try JSONDecoder().decode(SpiraConfiguration.self, from: data) }
        snapshot = value; error = nil
        readiness.receivePresentation(value.entry)
        updates.receivePresentation(value.updates)
        let language = AppLanguageMode(rawValue: text(.language)) ?? .automatic
        AppLanguageComposition.apply(language)
    }
    private func enqueue(_ request: SettingsServiceRequest, cancelled: @escaping () -> Bool, completion: @escaping (Result<SettingsServiceReply, Error>) -> Void) {
        guard !disconnected else { completion(.failure(SettingsConnectionError.unavailable)); return }
        commands.enqueue(request.id, command: request.command, deadline: request.deadline, operation: { [weak self] in
            guard let self else { completion(.failure(SettingsConnectionError.unavailable)); return }
            do {
                guard !cancelled() else { throw CancellationError() }
                guard request.deadline > Date() else { throw SettingsConnectionError.unavailable }
                let reply = try await self.transport.send(request)
                if let snapshot = reply.snapshot {
                    if reply.outcome?.status == .committed { try? self.receive(snapshot) }
                    else { try self.receive(snapshot) }
                }
                if reply.outcome?.status != .committed {
                    try Task.checkCancellation()
                    guard !cancelled() else { throw CancellationError() }
                }
                guard !self.disconnected else { throw SettingsConnectionError.unavailable }
                if reply.outcome?.status == .notCommitted, let diagnostic = reply.outcome?.diagnostic { throw diagnostic }
                if let failure = reply.failure { throw ConfigurationControlDiagnostic(code: "request_rejected", message: failure) }
                guard reply.snapshot != nil || reply.outcome != nil else { throw SettingsConnectionError.unavailable }
                completion(.success(reply))
            } catch { completion(.failure(error)) }
        }, rejected: { completion(.failure($0)) })
    }
    private func request(_ request: SettingsServiceRequest) async throws -> SettingsServiceReply {
        try Task.checkCancellation()
        let cancellation = SettingsCommandCancellation()
        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { continuation in
                enqueue(request, cancelled: { cancellation.isCancelled }) { continuation.resume(with: $0) }
            }
        }, onCancel: { [weak self] in
            cancellation.cancel()
            Task { @MainActor in self?.commands.cancel(request.id) }
        })
    }
    func command(_ request: SettingsServiceRequest) async throws {
        _ = try await self.request(request)
    }
    var shortcutTestTransport: ShortcutTestTransport {
        .init(targetName: snapshot?.shortcutTargetName, test: { [weak self] shortcut in
            guard let self, !self.disconnected else { return .unavailable }
            do {
                let reply = try await self.request(.init(.shortcutTest(shortcut)))
                try Task.checkCancellation()
                guard !self.disconnected, reply.failure == nil else { return .unavailable }
                return reply.shortcutTestResult ?? .failed
            } catch { return .failed }
        })
    }
    private func launch(_ operation: @escaping @MainActor () async -> Void) {
        guard !disconnected else { return }
        let id = UUID()
        tasks[id] = Task { @MainActor [weak self] in
            defer { self?.tasks.removeValue(forKey: id) }
            guard !Task.isCancelled else { return }
            await operation()
        }
    }
    func send(_ request: SettingsServiceRequest) {
        // Enqueue synchronously at the UI intent, not in an independently scheduled Task.
        enqueue(request, cancelled: { false }) { [weak self] result in
            guard let self, !self.disconnected else { return }
            if case .failure(let error) = result, !(error is CancellationError) { self.error = error.localizedDescription }
        }
    }
    private func poll() async {
        guard !polling, !disconnected else { return }
        polling = true; defer { polling = false }
        let request = SettingsServiceRequest(.snapshot(revision: snapshot?.revision))
        do { try await command(request); if !disconnected { refreshModels?() } }
        catch is CancellationError { }
        catch { if !disconnected { self.error = error.localizedDescription } }
    }
    func perform(_ operations: [GestureConfigurationCommand], previous: SpiraConfiguration) async throws -> SpiraConfiguration {
        guard !disconnected else { throw SettingsConnectionError.unavailable }
        guard previous == configuration else { throw SettingsConnectionError.stale }
        let call = SettingsServiceRequest(.configurationOperations(operations, revision: snapshot?.revision))
        do {
            let reply = try await request(call)
            guard reply.outcome?.status == .committed, reply.outcome?.committedRevision != nil else { throw SettingsWriteOutcomeUnknown(requestID: call.id) }
            if reply.snapshot == nil { await poll() }
            return configuration
        } catch let error as ConfigurationControlDiagnostic { throw error }
        catch { throw SettingsWriteOutcomeUnknown(requestID: call.id) }
    }
    func prepare(_ operations: [GestureConfigurationCommand], previous: SpiraConfiguration) async throws -> ConfigurationReview {
        guard previous == configuration, let revision = snapshot?.revision else { throw SettingsConnectionError.stale }
        let reply = try await request(.init(.prepareConfiguration(operations, revision: revision)))
        guard let review = reply.review else { throw SettingsConnectionError.unavailable }
        return review
    }
    func confirm(_ review: ConfigurationReview) async throws -> SpiraConfiguration {
        guard !disconnected else { throw SettingsConnectionError.unavailable }
        let call = SettingsServiceRequest(.confirmConfiguration(review.handle))
        do {
            let reply = try await request(call)
            guard reply.outcome?.status == .committed, reply.outcome?.committedRevision == review.prepared.candidateRevision else {
                throw SettingsWriteOutcomeUnknown(requestID: call.id)
            }
            // The mirror may lag a known successful publication. It is safe to
            // display that exact candidate, but never overwrite a newer mirror.
            return configuration == review.prepared.previous ? review.prepared.candidate : configuration
        } catch let error as ConfigurationControlDiagnostic { throw error }
        catch { throw SettingsWriteOutcomeUnknown(requestID: call.id) }
    }
    func writeResult(_ id: UUID) async throws -> ConfigurationWriteOutcome {
        let reply = try await request(.init(.writeResult(id)))
        guard let outcome = reply.outcome else { throw SettingsConnectionError.unavailable }
        return outcome
    }
    func readConfiguration() async throws -> SpiraConfiguration {
        let reply = try await request(.init(.snapshot(revision: nil)))
        guard reply.snapshot?.configuration != nil else { throw SettingsConnectionError.unavailable }
        return configuration
    }
    func prepareRecovery(data: Data?, diskRevision: String) async throws -> ConfigurationReview {
        guard let revision = snapshot?.revision else { throw SettingsConnectionError.unavailable }
        let reply = try await request(.init(.prepareRecovery(data: data, diskRevision: diskRevision, revision: revision)))
        guard let review = reply.review else { throw SettingsConnectionError.unavailable }
        return review
    }
    private func preferenceValue(_ preference: AppPreference) -> PreferenceValue {
        preference.normalized(snapshot?.preferences[preference.key])
    }
    func bool(_ preference: AppPreference) -> Bool {
        guard case .boolean(let value) = preferenceValue(preference) else { preconditionFailure("Not a Boolean preference") }
        return value
    }
    func number(_ preference: AppPreference) -> Double {
        guard case .number(let value) = preferenceValue(preference) else { preconditionFailure("Not a number preference") }
        return value
    }
    func text(_ preference: AppPreference) -> String {
        guard case .text(let value) = preferenceValue(preference) else { preconditionFailure("Not a text preference") }
        return value
    }
    func booleanBinding(_ preference: AppPreference) -> Binding<Bool> {
        .init(get: { self.bool(preference) }, set: { self.send(.init(.preference(preference, .boolean($0)))) })
    }
    func numberBinding(_ preference: AppPreference) -> Binding<Double> {
        .init(get: { self.number(preference) }, set: { self.send(.init(.preference(preference, .number($0)))) })
    }
    func textBinding(_ preference: AppPreference) -> Binding<String> {
        .init(get: { self.text(preference) }, set: { self.send(.init(.preference(preference, .text($0)))) })
    }
    func enumBinding<T: RawRepresentable>(_ preference: AppPreference, as type: T.Type) -> Binding<T> where T.RawValue == String {
        .init(get: {
            guard let value = T(rawValue: self.text(preference)) else { preconditionFailure("Preference enum does not match its definition") }
            return value
        }, set: { self.send(.init(.preference(preference, .text($0.rawValue)))) })
    }
    var touchTransport: TrackpadObservationTransport {
        .init(available: snapshot?.touchAvailable == true,
            stop: { [weak self] token in
                if self?.callbacks.removeValue(forKey: token)?.registered == true { self?.send(.init(.unsubscribe(token))) }
            },
            update: { [weak self] token, value in
                guard let self, callbacks[token] != nil else { return }
                callbacks[token]?.profileID = value.profileID
                if callbacks[token]?.registered == true { send(.init(.updateTouch(token: token, profileID: value.profileID))) }
            },
            observe: { [weak self] config, sink in
                guard let self else { return nil }
                let token = UUID(); callbacks[token] = .init(sink: sink, profileID: config.profileID)
                launch { [weak self] in
                    guard let self, callbacks[token] != nil else { return }
                    do {
                        try await command(.init(.subscribe(token: token, profileID: config.profileID)))
                        if let subscription = callbacks[token] {
                            callbacks[token]?.registered = true
                            if subscription.profileID != config.profileID { send(.init(.updateTouch(token: token, profileID: subscription.profileID))) }
                        } else { send(.init(.unsubscribe(token))) }
                    } catch {
                        callbacks.removeValue(forKey: token)
                        // A deadline may race an already admitted subscription. Explicit
                        // cleanup is harmless when it was never registered.
                        if !disconnected { send(.init(.unsubscribe(token))) }
                        if !disconnected, !(error is CancellationError) { self.error = error.localizedDescription }
                    }
                }
                return token
            })
    }
    func deliver(_ value: SettingsServiceEvent) {
        if value.open { openWindow?() }
        if let path = value.authorPackagePath {
            authorImportPaths.append(path)
            authorImportAvailable?()
        }
        for frame in value.touches { callbacks[frame.token]?.sink(frame.snapshot) }
    }
    func close() {
        guard !disconnected else { return }
        disconnected = true
        timer?.invalidate(); timer = nil
        commands.close()
        tasks.values.forEach { $0.cancel() }; tasks.removeAll()
        callbacks.removeAll(); openWindow = nil; refreshModels = nil
        updates.remoteAction = nil
        transport.close()
    }
    private func ownerLost() {
        guard !disconnected else { return }
        error = String(localized: L10n.Settings.settingsConnectionLost)
        close()
#if SETTINGS_VALIDATION
        Task { @MainActor in
            await SettingsHelperValidation.verifyOwnerLoss(session: self)
            SettingsLiveComposition.requestTermination()
        }
#else
        SettingsLiveComposition.requestTermination()
#endif
    }

}

private final class SettingsHelperEventSink: NSObject, SettingsEventProtocol {
    weak var session: SettingsHelperSession?
    func deliver(_ data: Data, reply: @escaping () -> Void) {
        guard data.count <= 2_000_000, let value = try? JSONDecoder().decode(SettingsServiceEvent.self, from: data) else { reply(); return }
        Task { @MainActor [weak self] in self?.session?.deliver(value); reply() }
    }
}
