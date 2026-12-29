import Foundation

/// Explicit state transition, polled only on the reserved native worker.
struct NativeWindowFullScreenTransition {
    typealias Outcome = NativeWindowOutcome
    let access: NativeWindowAccess
    let clock: () -> TimeInterval
    let wait: (TimeInterval) -> Void
    /// Transition polling stays on the reserved worker. No geometry writes enter a Space transition.
    func execute(_ enabled: Bool, target: NativeWindowTarget, ready: () -> Bool) -> Outcome {
        guard ready(), access.fullScreenWritable(target) else { return .unsupported }
        guard access.fullScreen(target) != enabled else { return .success }
        guard ready(), access.setFullScreen(target, enabled) else { return .failed }
        var last: CGRect?, stable = 0, stableSince: TimeInterval?
        for _ in 0..<60 {
            guard ready() else { return .expired }
            if access.fullScreen(target) == enabled, let frame = access.frame(target) {
                let unchanged = last.map { WindowGeometry.matches(frame, $0) } == true
                stable = unchanged ? stable + 1 : 0
                if !unchanged { stableSince = clock() }
                last = frame
                // AXFullScreen changes before the Space animation ends. Keep the worker
                // reserved through a quiet interval; an immediate inverse set can be ignored.
                if stable >= 3, let stableSince, clock() - stableSince >= 0.75, ready() { return .success }
            } else { last = nil; stable = 0; stableSince = nil }
            wait(0.05)
        }
        return .expired
    }

}
