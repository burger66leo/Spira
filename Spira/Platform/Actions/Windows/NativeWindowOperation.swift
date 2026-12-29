import Foundation

enum NativeWindowOutcome: Equatable {
    case success, unavailable, targetChanged, unsupported, failed, constrained, noHistory, expired
}

/// One captured identity and one absolute deadline across fullscreen and geometry phases.
final class NativeWindowOperation {
    let target: NativeWindowTarget
    let deadline: TimeInterval
    let access: NativeWindowAccess
    let clock: () -> TimeInterval
    let valid: () -> Bool
    let wait: (TimeInterval) -> Void
    private(set) var failure: NativeWindowOutcome?

    init(target: NativeWindowTarget, deadline: TimeInterval, access: NativeWindowAccess,
         clock: @escaping () -> TimeInterval, valid: @escaping () -> Bool, wait: @escaping (TimeInterval) -> Void) {
        self.target = target; self.deadline = deadline; self.access = access
        self.clock = clock; self.valid = valid; self.wait = wait
    }

    /// An unavailable AX read is not evidence of a different target. Only re-read;
    /// no write is admitted until the original identity is verified within the same deadline.
    func ready() -> Bool {
        guard failure == nil else { return false }
        while true {
            guard valid() else { return reject(.targetChanged) }
            guard clock() < deadline else { return reject(.expired) }
            guard access.permitted() else { return reject(.unavailable) }
            if let pid = access.foregroundPID() {
                guard pid == target.pid else { return reject(.targetChanged) }
                if let focused = access.focused(target.pid) {
                    guard focused == target else { return reject(.targetChanged) }
                    guard valid() else { return reject(.targetChanged) }
                    guard clock() < deadline else { return reject(.expired) }
                    return true
                }
            }
            let remaining = deadline - clock()
            guard remaining > 0 else { return reject(.expired) }
            wait(min(0.01, remaining))
        }
    }

    /// Terminal rejection is sticky even if a later read would recover focus.
    private func reject(_ reason: NativeWindowOutcome) -> Bool { failure = reason; return false }
}
