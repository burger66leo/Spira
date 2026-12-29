import Foundation
import Darwin

protocol SettingsEventProtocol {
    func deliver(_ data: Data, reply: @escaping () -> Void)
}

enum SettingsConnectionError: Error, LocalizedError {
    case unavailable, stale
    var errorDescription: String? {
        switch self {
        case .unavailable: String(localized: L10n.Settings.settingsConnectionLost)
        case .stale: String(localized: L10n.Settings.settingsChanged)
        }
    }
}

enum SettingsSocketKind: UInt8 { case request, reply, event, acknowledgement, cancel }
private struct SettingsSocketEvent: Codable { let id: UUID; let data: Data }

/// Length-prefixed messages, bounded writes and a dedicated reader keep AppKit out of IPC waits.
final class SettingsSocketPeer: SettingsEventProtocol {
    let processIdentifier: pid_t
    let effectiveUserIdentifier: uid_t
    var invalidationHandler: (() -> Void)?
    var onMessage: ((SettingsSocketKind, Data) -> Void)?
    var onEvent: ((Data, @escaping () -> Void) -> Void)?
    private let fd: Int32
    private let lock = NSLock()
    private let writer = DispatchQueue(label: "tw.com.prizm.spira.settings-write", qos: .userInitiated)
    private let io = DispatchGroup()
    private var active = true
    private var started = false
    private var queuedBytes = 0
    private var acknowledgements: [UUID: () -> Void] = [:]
    static let maximumMessage = 8_000_000

    init(fd: Int32) throws {
        self.fd = fd
        var uid: uid_t = 0, gid: gid_t = 0, pid: pid_t = 0
        var size = socklen_t(MemoryLayout<pid_t>.size)
        guard getpeereid(fd, &uid, &gid) == 0, getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) == 0,
              uid == getuid(), pid > 0 else { Darwin.close(fd); throw SettingsConnectionError.unavailable }
        processIdentifier = pid; effectiveUserIdentifier = uid
        var flag: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &flag, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) & ~O_NONBLOCK)
    }
    func resume() {
        lock.lock()
        guard active, !started else { lock.unlock(); return }
        started = true; io.enter(); lock.unlock()
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            defer { invalidate(); io.leave() }
            while isActive {
                guard let header = readExactly(4) else { return }
                let count = header.withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self).bigEndian) }
                guard count > 0, count <= Self.maximumMessage, let bytes = readExactly(count),
                      let first = bytes.first, let kind = SettingsSocketKind(rawValue: first) else { return }
                let payload = Data(bytes.dropFirst())
                switch kind {
                case .event:
                    guard let event = try? JSONDecoder().decode(SettingsSocketEvent.self, from: payload) else { return }
                    let acknowledge = { [weak self] in
                        guard let data = try? JSONEncoder().encode(event.id) else { return }
                        try? self?.send(.acknowledgement, data)
                    }
                    if let onEvent { onEvent(event.data, acknowledge) } else { acknowledge() }
                case .acknowledgement:
                    guard let id = try? JSONDecoder().decode(UUID.self, from: payload) else { return }
                    lock.lock(); let callback = acknowledgements.removeValue(forKey: id); lock.unlock()
                    callback?()
                case .request, .reply, .cancel: onMessage?(kind, payload)
                }
            }
        }
    }
    var isActive: Bool { lock.lock(); defer { lock.unlock() }; return active }
    private func readExactly(_ count: Int) -> Data? {
        var data = Data(count: count)
        var offset = 0
        while offset < count, isActive {
            let read = data.withUnsafeMutableBytes { Darwin.recv(fd, $0.baseAddress!.advanced(by: offset), count - offset, 0) }
            if read < 0, errno == EINTR { continue }
            guard read > 0 else { return nil }; offset += read
        }
        return offset == count ? data : nil
    }
    func send(_ kind: SettingsSocketKind, _ data: Data) throws {
        guard data.count + 1 <= Self.maximumMessage else { throw SettingsConnectionError.unavailable }
        var length = UInt32(data.count + 1).bigEndian
        var packet = withUnsafeBytes(of: &length) { Data($0) }
        packet.append(kind.rawValue); packet.append(data)
        lock.lock()
        guard active, queuedBytes + packet.count <= 16_000_000 else { lock.unlock(); throw SettingsConnectionError.unavailable }
        queuedBytes += packet.count; io.enter(); lock.unlock()
        writer.async { [self, packet] in
            defer { lock.lock(); queuedBytes -= packet.count; lock.unlock(); io.leave() }
            var offset = 0
            while offset < packet.count, isActive {
                let written = packet.withUnsafeBytes { Darwin.send(fd, $0.baseAddress!.advanced(by: offset), packet.count - offset, 0) }
                if written < 0, errno == EINTR { continue }
                guard written > 0 else { invalidate(); return }; offset += written
            }
        }
    }
    func deliver(_ data: Data, reply: @escaping () -> Void) {
        let id = UUID()
        lock.lock()
        guard active, acknowledgements.count < 2 else { lock.unlock(); invalidate(); return }
        acknowledgements[id] = reply; lock.unlock()
        do { try send(.event, JSONEncoder().encode(SettingsSocketEvent(id: id, data: data))) }
        catch { invalidate() }
    }
    func invalidate() {
        lock.lock()
        guard active else { lock.unlock(); return }
        active = false; acknowledgements.removeAll(); lock.unlock()
        // shutdown wakes blocked readers/writers. close waits until no I/O can reuse this fd.
        _ = shutdown(fd, SHUT_RDWR)
        io.notify(queue: writer) { [fd] in Darwin.close(fd) }
        invalidationHandler?()
    }
    static func address(_ path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        let bytes = Array(path.utf8) + [0]
        guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw SettingsConnectionError.unavailable }
        address.sun_family = sa_family_t(AF_UNIX); address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return address
    }
    static func connect(_ url: URL, expectedPID: pid_t) throws -> SettingsSocketPeer {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw SettingsConnectionError.unavailable }
        // The local handshake is nonblocking; a full/unavailable listener fails
        // instead of making the helper's MainActor wait for its backlog.
        guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { Darwin.close(fd); throw SettingsConnectionError.unavailable }
        var address: sockaddr_un
        do { address = try Self.address(url.path) } catch { Darwin.close(fd); throw error }
        let connected = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
        } }
        guard connected == 0 else { Darwin.close(fd); throw SettingsConnectionError.unavailable }
        let peer = try SettingsSocketPeer(fd: fd)
        guard peer.processIdentifier == expectedPID else { peer.invalidate(); throw SettingsConnectionError.unavailable }
        return peer
    }
}

final class SettingsSocketListener {
    private let fd: Int32
    private let lock = NSLock()
    private var active = true
    private let source: DispatchSourceRead
    init(url: URL, accept: @escaping (SettingsSocketPeer) -> Void) throws {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw SettingsConnectionError.unavailable }
        self.fd = fd
        var address: sockaddr_un
        do { address = try SettingsSocketPeer.address(url.path) } catch { Darwin.close(fd); throw error }
        let bound = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
        } }
        guard bound == 0, chmod(url.path, 0o600) == 0, listen(fd, 4) == 0 else { Darwin.close(fd); throw SettingsConnectionError.unavailable }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC); _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: DispatchQueue(label: "tw.com.prizm.spira.settings-accept"))
        source.setEventHandler { [weak self] in
            guard let self else { return }
            while isActive {
                let client = Darwin.accept(fd, nil, nil)
                if client < 0, errno == EINTR { continue }
                guard client >= 0 else { return }
                if let peer = try? SettingsSocketPeer(fd: client) { accept(peer) }
            }
        }
        source.setCancelHandler { Darwin.close(fd) }
        source.resume()
    }
    var isActive: Bool { lock.lock(); defer { lock.unlock() }; return active }
    func stop() { lock.lock(); let old = active; active = false; lock.unlock(); if old { source.cancel() } }
    deinit { source.cancel() }
}

/// Every wait is suspended, bounded and resumed exactly once. Cancellation removes
/// the call before notifying its authenticated owner; late replies are discarded.
final class SettingsServiceConnection {
    let connection: SettingsSocketPeer
    var onDisconnect: (() -> Void)?
    private let lock = NSLock()
    private var pending: [UUID: Call] = [:]
    private var closed = false
    private let now: () -> Date
    var pendingCallCount: Int { lock.lock(); defer { lock.unlock() }; return pending.count }
    private final class Call {
        let deadline: Date
        init(deadline: Date) { self.deadline = deadline }
        private let lock = NSLock()
        private var continuation: CheckedContinuation<SettingsServiceReply, Error>?
        private var result: Result<SettingsServiceReply, Error>?
        private var timeout: Task<Void, Never>?
        var finished: Bool { lock.lock(); defer { lock.unlock() }; return result != nil }
        func install(_ continuation: CheckedContinuation<SettingsServiceReply, Error>) {
            lock.lock()
            if let result { lock.unlock(); continuation.resume(with: result) }
            else { self.continuation = continuation; lock.unlock() }
        }
        func finish(_ result: Result<SettingsServiceReply, Error>) {
            lock.lock()
            guard self.result == nil else { lock.unlock(); return }
            self.result = result; let continuation = self.continuation; self.continuation = nil
            let timeout = self.timeout; self.timeout = nil; lock.unlock()
            timeout?.cancel(); continuation?.resume(with: result)
        }
        func setTimeout(_ task: Task<Void, Never>) {
            lock.lock(); if result == nil { timeout = task; lock.unlock() }
            else { lock.unlock(); task.cancel() }
        }
    }
    init(endpoint: URL, expectedOwnerPID: pid_t, now: @escaping () -> Date = Date.init) throws {
        self.now = now
        connection = try SettingsSocketPeer.connect(endpoint, expectedPID: expectedOwnerPID)
        connection.onMessage = { [weak self] kind, data in
            guard kind == .reply, let reply = try? JSONDecoder().decode(SettingsServiceReply.self, from: data), let self else { return }
            lock.lock(); let call = pending.removeValue(forKey: reply.id); lock.unlock()
            if let call {
                call.finish(call.deadline > self.now() ? .success(reply) : .failure(SettingsConnectionError.unavailable))
            }
        }
        connection.invalidationHandler = { [weak self] in self?.disconnected() }
    }
    deinit { connection.invalidate() }
    func disconnected() {
        lock.lock(); guard !closed else { lock.unlock(); return }
        closed = true; let calls = Array(pending.values); pending.removeAll(); lock.unlock()
        calls.forEach { $0.finish(.failure(SettingsConnectionError.unavailable)) }
        onDisconnect?()
    }
    func close() { disconnected(); connection.invalidate() }
    private func finish(_ id: UUID, call: Call, error: Error) {
        lock.lock(); let registered = pending[id] === call
        if registered { pending.removeValue(forKey: id) }; lock.unlock()
        call.finish(.failure(error))
        if registered, let data = try? JSONEncoder().encode(id) { try? connection.send(.cancel, data) }
    }
    func send(_ request: SettingsServiceRequest) async throws -> SettingsServiceReply {
        let data = try JSONEncoder().encode(request), call = Call(deadline: request.deadline)
        let remaining = request.deadline.timeIntervalSince(now())
        guard data.count <= 6_000_000, remaining > 0, remaining <= 65 else { throw SettingsConnectionError.unavailable }
        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { continuation in
                call.install(continuation)
                lock.lock()
                guard !closed, pending.count < 32, pending[request.id] == nil, !call.finished else {
                    lock.unlock(); call.finish(.failure(SettingsConnectionError.unavailable)); return
                }
                pending[request.id] = call
                if Task.isCancelled { lock.unlock(); finish(request.id, call: call, error: CancellationError()); return }
                // Admission and enqueue are atomic relative to cancellation, so a cancel
                // frame can never overtake the request on the socket's serial writer.
                do { try connection.send(.request, data) }
                catch { lock.unlock(); finish(request.id, call: call, error: error); return }
                lock.unlock()
                call.setTimeout(Task { [weak self, weak call] in
                    do { try await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000)) }
                    catch { return }
                    guard let call else { return }
                    self?.finish(request.id, call: call, error: SettingsConnectionError.unavailable)
                })
            }
        }, onCancel: { [weak self] in self?.finish(request.id, call: call, error: CancellationError()) })
    }
}

/// FIFO within a responsibility. Shortcut testing never holds the state lane.
@MainActor final class SettingsCommandQueue {
    enum Lane: Hashable { case state, shortcut }
    private struct Job {
        let id: UUID
        let operation: @MainActor () async -> Void
        let rejected: (Error) -> Void
    }
    private var pending: [Lane: [Job]] = [:]
    private var running: [Lane: (UUID, Task<Void, Never>)] = [:]
    private var deadlines: [UUID: Task<Void, Never>] = [:]
    private var closed = false
    func enqueue(_ id: UUID, command: SettingsCommand, deadline: Date, operation: @escaping @MainActor () async -> Void,
                 rejected: @escaping (Error) -> Void) {
        let remaining = deadline.timeIntervalSinceNow
        guard remaining > 0, remaining <= 65, !closed, pending.values.reduce(0, { $0 + $1.count }) + running.count < 32 else {
            rejected(SettingsConnectionError.unavailable); return
        }
        let lane: Lane
        switch command { case .shortcutTest: lane = .shortcut; default: lane = .state }
        pending[lane, default: []].append(.init(id: id, operation: operation, rejected: rejected))
        deadlines[id] = Task { @MainActor [weak self] in
            do { try await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000)) } catch { return }
            self?.removePending(id, error: SettingsConnectionError.unavailable)
        }
        start(lane)
    }
    private func start(_ lane: Lane) {
        guard !closed, running[lane] == nil, var jobs = pending[lane], !jobs.isEmpty else { return }
        let job = jobs.removeFirst(); pending[lane] = jobs
        deadlines.removeValue(forKey: job.id)?.cancel()
        let task = Task { @MainActor [weak self] in
            if Task.isCancelled { job.rejected(CancellationError()) } else { await job.operation() }
            self?.running.removeValue(forKey: lane)
            self?.start(lane)
        }
        running[lane] = (job.id, task)
    }
    func cancel(_ id: UUID) {
        for (lane, value) in running where value.0 == id { running[lane]?.1.cancel() }
        removePending(id, error: CancellationError())
    }
    private func removePending(_ id: UUID, error: Error) {
        deadlines.removeValue(forKey: id)?.cancel()
        for lane in Array(pending.keys) {
            let removed = pending[lane, default: []].filter { $0.id == id }
            pending[lane]?.removeAll { $0.id == id }
            removed.forEach { $0.rejected(error) }
        }
    }
    func close() {
        guard !closed else { return }; closed = true
        running.values.forEach { $0.1.cancel() }
        deadlines.values.forEach { $0.cancel() }; deadlines.removeAll()
        let rejected = pending.values.flatMap { $0 }; pending.removeAll()
        rejected.forEach { $0.rejected(CancellationError()) }
    }
}

/// The socket reader registers before hopping actors. Absence means completed or
/// never admitted; cancelling either is harmless and needs no tombstone history.
final class SettingsRequestAdmission {
    private let lock = NSLock()
    private var requests: [UUID: ConfigurationCommitGate] = [:]
    private var references: [UUID: Int] = [:]
    func register(_ id: UUID, replayable: Bool = false) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard references.values.reduce(0, +) < 32 else { return false }
        if requests[id] != nil {
            guard replayable else { return false }
            references[id, default: 0] += 1
            return true
        }
        requests[id] = .init(); references[id] = 1; return true
    }
    func gate(_ id: UUID) -> ConfigurationCommitGate? { lock.lock(); defer { lock.unlock() }; return requests[id] }
    func cancel(_ id: UUID) -> Bool { gate(id)?.cancel() ?? false }
    func valid(_ id: UUID) -> Bool { gate(id)?.valid ?? false }
    func complete(_ id: UUID) {
        lock.lock(); defer { lock.unlock() }
        let remaining = (references[id] ?? 1) - 1
        if remaining > 0 { references[id] = remaining }
        else { references.removeValue(forKey: id); requests.removeValue(forKey: id) }
    }
    func clear() {
        lock.lock(); let gates = Array(requests.values); requests.removeAll(); references.removeAll(); lock.unlock()
        gates.forEach { $0.cancel() }
    }
}

/// Caller cancellation is visible before its MainActor cleanup task can run.
final class SettingsCommandCancellation {
    private let lock = NSLock()
    private var cancelled = false
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
    func cancel() { lock.lock(); cancelled = true; lock.unlock() }
}
