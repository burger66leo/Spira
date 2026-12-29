import Foundation
import Darwin
import CryptoKit
import SpiraExtensionKit

/// Bounded, single-request Unix socket connections; no implicit launch or retry.
public enum ControlSocket {
    public static let maximumBytes = 2_000_000
    public static func endpoint(appPath: String) -> URL {
        let hash = SHA256.hash(data: Data(URL(fileURLWithPath: appPath).standardizedFileURL.path.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
        return URL(fileURLWithPath: "/tmp/spira-control-\(getuid())/\(hash).sock")
    }
    static func address(_ url: URL) throws -> sockaddr_un {
        var a = sockaddr_un(); a.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(url.path.utf8CString)
        guard bytes.count <= MemoryLayout.size(ofValue: a.sun_path) else { throw ControlFailure("control.path_too_long", message: "Socket path is too long.") }
        withUnsafeMutableBytes(of: &a.sun_path) { target in bytes.withUnsafeBytes { target.copyBytes(from: $0) } }
        a.sun_len = UInt8(MemoryLayout<sockaddr_un>.size); return a
    }
    static func prepare(_ fd: Int32, timeout: Int) {
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        var t = timeval(tv_sec: timeout, tv_usec: 0); var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &t, socklen_t(MemoryLayout.size(ofValue: t)))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &t, socklen_t(MemoryLayout.size(ofValue: t)))
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout.size(ofValue: one)))
    }
    public static func peerPID(_ fd: Int32) throws -> pid_t {
        var uid: uid_t = 0; var gid: gid_t = 0; var pid: pid_t = 0
        var size = socklen_t(MemoryLayout.size(ofValue: pid))
        guard getpeereid(fd, &uid, &gid) == 0, uid == getuid(),
              getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) == 0, pid > 0 else {
            throw ControlFailure("control.peer_denied", message: "Peer is not owned by the current user.")
        }; return pid
    }
    public static func executable(_ pid: pid_t) -> String? {
        var bytes = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &bytes, UInt32(bytes.count)) > 0 else { return nil }
        return String(cString: bytes)
    }
    static func read(_ fd: Int32, count: Int) throws -> Data {
        var data = Data(count: count); var offset = 0
        try data.withUnsafeMutableBytes { p in
            while offset < count {
                let n = Darwin.recv(fd, p.baseAddress!.advanced(by: offset), count - offset, 0)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { throw ControlFailure("control.transport_unknown", message: "Connection ended or timed out. Query the request before retrying a write.") }
                offset += n
            }
        }; return data
    }
    static func receive(_ fd: Int32) throws -> Data {
        let header = try read(fd, count: 4)
        let count = header.reduce(0) { ($0 << 8) | Int($1) }
        guard count > 0, count <= maximumBytes else { throw ControlFailure("control.message_too_large", message: "Message exceeds 2 MB.") }
        return try read(fd, count: count)
    }
    static func send(_ data: Data, fd: Int32) throws {
        guard data.count <= maximumBytes else { throw ControlFailure("control.message_too_large", message: "Message exceeds 2 MB.") }
        var length = UInt32(data.count).bigEndian
        var wire = withUnsafeBytes(of: &length) { Data($0) }; wire.append(data)
        var offset = 0
        try wire.withUnsafeBytes { p in
            while offset < wire.count {
                let n = Darwin.send(fd, p.baseAddress!.advanced(by: offset), wire.count - offset, 0)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { throw ControlFailure("control.transport_unknown", message: "Response unavailable. Query the request before retrying a write.") }; offset += n
            }
        }
    }
    public static func perform(_ request: ControlRequest, appPath: String, timeout: Int = 10) throws -> ControlResponse {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw POSIXError(.EIO) }; defer { close(fd) }
        prepare(fd, timeout: timeout)
        var a = try address(endpoint(appPath: appPath))
        let connected = withUnsafePointer(to: &a) { p in p.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        guard connected == 0 else { throw ControlFailure("control.unavailable", message: "Open the selected Spira App to use configuration commands.") }
        let pid = try peerPID(fd)
        let expected = URL(fileURLWithPath: appPath).appendingPathComponent("Contents/MacOS/Spira").resolvingSymlinksInPath().path
        guard executable(pid).map({ URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }) == expected else {
            throw ControlFailure("control.wrong_app", message: "Socket peer is not the selected Spira executable.")
        }
        try send(JSONEncoder().encode(request), fd: fd)
        let response = try JSONDecoder().decode(ControlResponse.self, from: receive(fd))
        guard response.requestID == request.id, response.command == request.command, response.controlProtocolVersion == ControlProtocol.version, response.cliProtocolVersion == ControlProtocol.cliVersion else {
            throw ControlFailure("control.invalid_response", message: "Response does not match this request.")
        }; return response
    }
}

public final class ControlSocketListener {
    private let fd: Int32
    private let url: URL
    private let lock = NSLock()
    private var inode: ino_t = 0
    private var device: dev_t = 0
    private var stopped = false
    private var loopStarted = false
    private var descriptorClosed = false
    private var peers: Set<Int32> = []
    public typealias Completion = (ControlResponse) -> Void
    public typealias Cancellation = () -> Void
    private let handler: (ControlRequest, @escaping Completion) -> Cancellation
    public convenience init(appPath: String, handler: @escaping (ControlRequest) -> ControlResponse) throws {
        try self.init(appPath: appPath, asynchronousHandler: { request, complete in
            complete(handler(request)); return {}
        })
    }
    public init(appPath: String, asynchronousHandler: @escaping (ControlRequest, @escaping Completion) -> Cancellation) throws {
        self.handler = asynchronousHandler; url = ControlSocket.endpoint(appPath: appPath)
        let root = url.deletingLastPathComponent(); let fm = FileManager.default
        if !fm.fileExists(atPath: root.path) { try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]) }
        let attrs = try fm.attributesOfItem(atPath: root.path)
        guard attrs[.type] as? FileAttributeType == .typeDirectory, (attrs[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
              (attrs[.posixPermissions] as? NSNumber)?.intValue == 0o700 else { throw ControlFailure("control.unsafe_directory", message: "Control socket directory is not private.") }
        fd = socket(AF_UNIX, SOCK_STREAM, 0); guard fd >= 0 else { throw POSIXError(.EIO) }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        var a = try ControlSocket.address(url)
        // Only retire a stale endpoint after confirming there is no listening owner.
        if fm.fileExists(atPath: url.path) {
            let probe = socket(AF_UNIX, SOCK_STREAM, 0)
            let result = withUnsafePointer(to: &a) { p in p.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(probe, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
            let code = errno; close(probe)
            guard result != 0, code == ECONNREFUSED else { close(fd); descriptorClosed = true; throw ControlFailure("control.busy", message: "A control endpoint is already active.") }
            try fm.removeItem(at: url)
        }
        let result = withUnsafePointer(to: &a) { p in p.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        guard result == 0, chmod(url.path, 0o600) == 0, listen(fd, 8) == 0 else { close(fd); descriptorClosed = true; throw POSIXError(.EIO) }
        var info = stat(); if lstat(url.path, &info) == 0 { inode = info.st_ino; device = info.st_dev }
        loopStarted = true
        DispatchQueue.global(qos: .utility).async { [self] in acceptLoop() }
    }
    private func acceptLoop() {
        defer {
            lock.lock()
            if !descriptorClosed { close(fd); descriptorClosed = true }
            lock.unlock()
        }
        while true {
            lock.lock(); let done = stopped; lock.unlock(); if done { break }
            let peer = Darwin.accept(fd, nil, nil)
            if peer < 0 { if errno == EINTR { continue }; break }
            lock.lock()
            if stopped || peers.count >= 8 { lock.unlock(); close(peer); continue }
            peers.insert(peer); lock.unlock()
            DispatchQueue.global(qos: .utility).async { [weak self] in
                guard let self else { close(peer); return }
                defer { self.lock.lock(); self.peers.remove(peer); self.lock.unlock(); close(peer) }
                do {
                    ControlSocket.prepare(peer, timeout: 10); _ = try ControlSocket.peerPID(peer)
                    let request = try JSONDecoder().decode(ControlRequest.self, from: ControlSocket.receive(peer))
                    let result = ResponseSlot()
                    let cancel = self.handler(request) { result.complete($0) }
                    defer { cancel() }
                    let deadline = Date().addingTimeInterval(10)
                    while !result.wait() {
                        guard Date() < deadline else { throw POSIXError(.ETIMEDOUT) }
                        var descriptor = pollfd(fd: peer, events: Int16(POLLIN), revents: 0)
                        let status = Darwin.poll(&descriptor, 1, 0)
                        if status > 0 {
                            if descriptor.revents & Int16(POLLHUP | POLLERR | POLLNVAL) != 0 { throw POSIXError(.ECONNRESET) }
                            if descriptor.revents & Int16(POLLIN) != 0 {
                                var byte: UInt8 = 0
                                if recv(peer, &byte, 1, MSG_PEEK | MSG_DONTWAIT) == 0 { throw POSIXError(.ECONNRESET) }
                            }
                        }
                    }
                    guard let response = result.value else { throw POSIXError(.EIO) }
                    try ControlSocket.send(JSONEncoder().encode(response), fd: peer)
                } catch { /* Invalid or disconnected clients acquire no operation. */ }
            }
        }
    }
    private final class ResponseSlot {
        private let lock = NSLock()
        private let semaphore = DispatchSemaphore(value: 0)
        private var response: ControlResponse?
        func complete(_ value: ControlResponse) {
            lock.lock(); defer { lock.unlock() }
            guard response == nil else { return }
            response = value; semaphore.signal()
        }
        func wait() -> Bool { semaphore.wait(timeout: .now() + 0.05) == .success }
        var value: ControlResponse? { lock.lock(); defer { lock.unlock() }; return response }
    }
    public func stop() {
        lock.lock(); guard !stopped else { lock.unlock(); return }; stopped = true
        for peer in peers { shutdown(peer, SHUT_RDWR) }
        if !descriptorClosed {
            shutdown(fd, SHUT_RDWR)
            if !loopStarted { close(fd); descriptorClosed = true }
        }
        var info = stat()
        if lstat(url.path, &info) == 0, info.st_ino == inode, info.st_dev == device { unlink(url.path) }
        lock.unlock()
    }
    deinit { stop() }
}
