import Foundation
import Darwin

/// Owns child processes and bounded output. No Action, Profile or presentation policy.
actor CommandProcessRunner {
    struct Output: Sendable {
        let status: Int32
        let stdout: String
        let stderr: String
        let truncated: Bool
    }
    enum Failure: Error { case busy, timedOut, cancelled, launch(String) }
    private var operations: [UUID: ProcessCancellation] = [:]
    private var accepting = true
    private var shutdownWaiters: [CheckedContinuation<Void, Never>] = []

    func run(_ executable: String, arguments: [String], directory: String? = nil,
             timeout: TimeInterval, outputLimit: Int = 262_144, onLaunch: @escaping () -> Void = {}) async throws -> Output {
        try Task.checkCancellation()
        guard accepting, operations.count < 8 else { throw Failure.busy }
        let id = UUID(), cancellation = ProcessCancellation()
        operations[id] = cancellation
        defer {
            operations[id] = nil
            if operations.isEmpty {
                let waiters = shutdownWaiters; shutdownWaiters.removeAll()
                for waiter in waiters { waiter.resume() }
            }
        }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                // Blocking pipe/process work must not occupy Swift's cooperative executor.
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        continuation.resume(returning: try Self.perform(executable, arguments: arguments, directory: directory,
                            timeout: timeout, outputLimit: outputLimit, cancellation: cancellation, onLaunch: onLaunch))
                    } catch { continuation.resume(throwing: error) }
                }
            }
        } onCancel: { cancellation.cancel() }
    }

    func shutdown() async {
        accepting = false
        for operation in operations.values { operation.cancel() }
        // Once shutdown begins, caller cancellation cannot abandon owned child cleanup.
        guard !operations.isEmpty else { return }
        await withCheckedContinuation { shutdownWaiters.append($0) }
    }

    private nonisolated static func perform(_ executable: String, arguments: [String], directory: String?,
                                            timeout: TimeInterval, outputLimit: Int, cancellation: ProcessCancellation, onLaunch: () -> Void) throws -> Output {
        let process = Process(), stdout = Pipe(), stderr = Pipe()
        process.executableURL = URL(fileURLWithPath: executable); process.arguments = arguments
        if let directory, !directory.isEmpty { process.currentDirectoryURL = URL(fileURLWithPath: directory) }
        process.standardOutput = stdout; process.standardError = stderr
        process.standardInput = FileHandle.nullDevice
        defer {
            try? stdout.fileHandleForReading.close(); try? stderr.fileHandleForReading.close()
            try? stdout.fileHandleForWriting.close(); try? stderr.fileHandleForWriting.close()
        }
        guard !cancellation.isCancelled else { throw Failure.cancelled }
        do { try process.run() } catch { throw Failure.launch(error.localizedDescription) }
        onLaunch()
        try? stdout.fileHandleForWriting.close(); try? stderr.fileHandleForWriting.close()
        for fd in [stdout.fileHandleForReading.fileDescriptor, stderr.fileHandleForReading.fileDescriptor] {
            _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        }
        var out = Data(), err = Data(), truncated = false
        func drain(_ handle: FileHandle, into data: inout Data) {
            var bytes = [UInt8](repeating: 0, count: 8192)
            // Bound each turn too, so an endlessly writing child cannot starve cancellation.
            for _ in 0..<64 {
                let count = read(handle.fileDescriptor, &bytes, bytes.count)
                guard count > 0 else { break }
                let remaining = max(0, outputLimit - data.count)
                data.append(contentsOf: bytes.prefix(min(count, remaining)))
                if count > remaining { truncated = true }
            }
        }
        let start = ProcessInfo.processInfo.systemUptime
        var stopped: Failure?, stopTime: TimeInterval?
        while process.isRunning {
            drain(stdout.fileHandleForReading, into: &out); drain(stderr.fileHandleForReading, into: &err)
            let now = ProcessInfo.processInfo.systemUptime
            if stopped == nil {
                if cancellation.isCancelled { stopped = .cancelled }
                else if now - start >= timeout { stopped = .timedOut }
                if stopped != nil { stopTime = now; process.terminate() }
            } else if let stopTime, now - stopTime >= 1, process.isRunning {
                // Only the still-owned child is killed; this does not undo Shortcut side effects.
                _ = kill(process.processIdentifier, SIGKILL)
            }
            Thread.sleep(forTimeInterval: 0.02)
        }
        process.waitUntilExit()
        drain(stdout.fileHandleForReading, into: &out); drain(stderr.fileHandleForReading, into: &err)
        if let stopped { throw stopped }
        if cancellation.isCancelled { throw Failure.cancelled }
        return Output(status: process.terminationStatus, stdout: String(decoding: out, as: UTF8.self),
                      stderr: String(decoding: err, as: UTF8.self), truncated: truncated)
    }
}

private final class ProcessCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
    func cancel() { lock.lock(); cancelled = true; lock.unlock() }
}
