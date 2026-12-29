import Foundation
import SpiraExtensionKit

enum NativeWindowPreviewResult: Equatable {
    case deferred, expired, unavailable, noHistory, destination(CGRect), exitFullScreen
}

/// Single-worker state. No AX operation or history belongs to the Settings helper.
final class NativeWindowEngine {
    static let previewTimeout: TimeInterval = 0.5
    static func executionTimeout(_ request: NativeWindowRequest) -> TimeInterval {
        request.isFullScreenTransition || request.command == .restore ? 3 : 0.5
    }
    typealias Outcome = NativeWindowOutcome
    let access: NativeWindowAccess
    private let restoreHistory: NativeWindowHistory
    var history: [NativeWindowHistory.Entry] { restoreHistory.entries }
    let clock: () -> TimeInterval
    let wait: (TimeInterval) -> Void
    init(access: NativeWindowAccess, historyLimit: Int = 64, clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         wait: @escaping (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }) {
        self.access = access; self.restoreHistory = .init(limit: historyLimit, clock: clock); self.clock = clock; self.wait = wait
    }
    func purge(pid: pid_t? = nil) { restoreHistory.purge(pid: pid) }
    func purgeClosed() {
        purge()
        let deadline = clock() + 0.4
        var closed: [NativeWindowTarget] = []
        for entry in history {
            guard clock() < deadline else { break }
            if access.frame(entry.target) == nil { closed.append(entry.target) }
        }
        closed.forEach { restoreHistory.remove(target: $0) }
    }
    func capture(pid: pid_t) -> NativeWindowTarget? {
        guard access.permitted(), access.foregroundPID() == pid else { return nil }
        let target = access.focused(pid)
        guard access.foregroundPID() == pid else { return nil }
        return target
    }
    /// Read-only prediction: the same captured target, geometry and owned restore baseline.
    func preview(_ request: NativeWindowRequest, target: NativeWindowTarget,
                 displays: [WindowGeometry.Display], deadline: TimeInterval, valid: @escaping () -> Bool) -> NativeWindowPreviewResult {
        let command = request.command
        let operation = NativeWindowOperation(target: target, deadline: deadline, access: access, clock: clock, valid: valid, wait: wait)
        func ready() -> Bool { operation.ready() }
        if clock() >= deadline { return .expired }
        guard ready(), let fullScreen = access.fullScreen(target), let before = access.frame(target),
              let display = WindowGeometry.display(for: before, among: displays), ready() else { return clock() >= deadline ? .expired : .unavailable }
        if request.isFullScreenTransition {
            guard access.fullScreenWritable(target), ready() else { return clock() >= deadline ? .expired : .unavailable }
            if command == .enterFullScreen { return .destination(display.frame) }
            if !fullScreen { return .destination(before) }
            return .exitFullScreen // Never promise a guessed OS restoration frame.
        }
        guard fullScreen ? command == .restore : access.writable(target) else { return clock() >= deadline ? .expired : .unavailable }
        if fullScreen && !access.fullScreenWritable(target) { return clock() >= deadline ? .expired : .unavailable }
        let destination: CGRect?
        if command == .restore {
            destination = restoreHistory.ownedEntry(for: target, frame: before, fullScreen: fullScreen)?.baseline
            guard let destination, displays.contains(where: {
                WindowGeometry.valid($0.visibleFrame.intersection(destination))
            }) else { return ready() ? .noHistory : (clock() >= deadline ? .expired : .unavailable) }
        } else { destination = WindowGeometry.frame(for: request, display: display, currentWindow: before) }
        guard ready(), let destination else { return clock() >= deadline ? .expired : .unavailable }
        return .destination(destination)
    }

    func execute(_ request: NativeWindowRequest, target: NativeWindowTarget,
                 displays: [WindowGeometry.Display], deadline: TimeInterval, valid: @escaping () -> Bool) -> Outcome {
        purge()
        let operation = NativeWindowOperation(target: target, deadline: deadline,
            access: access, clock: clock, valid: valid, wait: wait)
        return perform(request, target: target, displays: displays, operation: operation)
    }
    private func perform(_ request: NativeWindowRequest, target: NativeWindowTarget,
                         displays: [WindowGeometry.Display], operation: NativeWindowOperation) -> Outcome {
        let command = request.command
        func ready() -> Bool { operation.ready() }
        guard access.permitted() else { return .unavailable }
        guard ready() else { return operation.failure ?? .expired }
        guard let fullScreen = access.fullScreen(target) else { return .unsupported }
        if request.isFullScreenTransition || (command == .restore && fullScreen) {
            guard let before = access.frame(target), WindowGeometry.display(for: before, among: displays) != nil else { return .unavailable }
            let previous = restoreHistory.ownedEntry(for: target, frame: before, fullScreen: fullScreen)
            let owned = previous != nil
            if !owned { restoreHistory.remove(target: target) }
            if command == .restore {
                guard owned, let previous else { return .noHistory }
                guard displays.contains(where: { WindowGeometry.valid($0.visibleFrame.intersection(previous.baseline)) }) else { return .unavailable }
            }
            let enabled = command == .enterFullScreen
            let outcome = NativeWindowFullScreenTransition(access: access, clock: clock, wait: wait)
                .execute(enabled, target: target, ready: ready)
            guard outcome == .success, ready() else {
                restoreHistory.remove(target: target)
                return operation.failure ?? outcome
            }
            guard let actual = access.frame(target) else { restoreHistory.remove(target: target); return .unavailable }
            if (enabled && !fullScreen) || owned {
                let baseline = owned ? previous!.baseline : before
                restoreHistory.remove(target: target)
                restoreHistory.record(target: target, baseline: baseline, placed: actual, fullScreen: enabled)
            }
            if command == .restore {
                return place(.command(.restore), target: target, displays: displays, operation: operation)
            }
            return .success
        }
        guard !fullScreen else { return .unsupported }
        return place(request, target: target, displays: displays, operation: operation)
    }
    private func place(_ request: NativeWindowRequest, target: NativeWindowTarget,
                       displays: [WindowGeometry.Display], operation: NativeWindowOperation) -> Outcome {
        let command = request.command
        let deadline = operation.deadline
        func ready() -> Bool { operation.ready() }
        guard ready() else { return operation.failure ?? .expired }
        guard access.writable(target) else { return .unsupported }
        guard clock() < deadline else { return .expired }
        guard let before = access.frame(target), let display = WindowGeometry.display(for: before, among: displays) else {
            restoreHistory.remove(target: target); return .unavailable
        }
        let previous = restoreHistory.ownedEntry(for: target, frame: before, fullScreen: false)
        let owned = previous != nil
        let baseline = owned ? previous!.baseline : before
        if !owned { restoreHistory.remove(target: target) }
        let destination: CGRect
        if command == .restore {
            guard owned else { return .noHistory }
            destination = baseline
            // Preserve deliberate spanning/partial-offscreen frames; reject a completely
            // unavailable baseline after display disconnect or reconfiguration.
            guard displays.contains(where: { WindowGeometry.valid($0.visibleFrame.intersection(baseline)) }) else { return .unavailable }
        } else {
            guard let frame = WindowGeometry.frame(for: request, display: display, currentWindow: before) else { return .unavailable }
            destination = frame
        }
        var writeFailed = false
        // Size/position/size accommodates app constraints without assuming an atomic AX setFrame.
        for step in command == .center ? [1] : [0, 1, 2] {
            guard ready() else { writeFailed = true; break }
            let wrote = step == 1 ? access.position(target, destination.origin) : access.size(target, destination.size)
            if !wrote { writeFailed = true; break }
        }
        guard clock() < deadline, let actual = access.frame(target) else {
            restoreHistory.remove(target: target); return .expired
        }
        var final = actual
        if command != .restore && command != .center && !WindowGeometry.matches(actual, destination) && ready() {
            let origin = WindowGeometry.constrainedOrigin(for: request, target: destination, actualSize: actual.size, visible: display.visibleFrame)
            if origin != actual.origin {
                if !access.position(target, origin) { writeFailed = true }
                guard clock() < deadline, let observed = access.frame(target) else {
                    restoreHistory.remove(target: target); return .expired
                }
                final = observed
            }
        }
        // Focus/permission/permit loss cannot establish ownership of partial work.
        guard ready() else { restoreHistory.remove(target: target); return operation.failure ?? .expired }
        let matched = WindowGeometry.matches(final, destination)
        restoreHistory.remove(target: target)
        if command == .restore && matched && !writeFailed { return .success }
        if !WindowGeometry.matches(final, before) || owned {
            restoreHistory.record(target: target, baseline: baseline, placed: final)
        }
        if writeFailed { return .failed }
        return matched ? .success : .constrained
    }
}
