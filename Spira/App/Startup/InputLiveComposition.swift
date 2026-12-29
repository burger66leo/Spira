import AppKit

/// App owns the process input adapter and supplies its native preferences.
enum InputLiveComposition {
    static let scrollSuppressor = ScrollSuppressor(freezePreference: {
        PreferenceStore().bool(.freezePointer)
    }, foreground: {
        guard let app = NSWorkspace.shared.frontmostApplication, let bundle = app.bundleIdentifier else { return nil }
        return .init(processID: app.processIdentifier, bundleIdentifier: bundle)
    })
}

/// Owns cadence and cancellation. Each hardware and MainActor fallback pulse rechecks admission.
final class HapticPulseScheduler {
    private let lock = NSRecursiveLock()
    private var generation: UInt64 = 0
    private var nextPulse = 0.0
    private let clock: () -> TimeInterval
    private let schedule: (TimeInterval, @escaping () -> Void) -> Void
    private let main: (@escaping () -> Void) -> Void
    private static let queue = DispatchQueue(label: "tw.com.prizm.spira.haptics", qos: .userInteractive)

    init(clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         schedule: @escaping (TimeInterval, @escaping () -> Void) -> Void = { delay, work in
             HapticPulseScheduler.queue.asyncAfter(deadline: .now() + delay, execute: work)
         }, main: @escaping (@escaping () -> Void) -> Void = { work in DispatchQueue.main.async(execute: work) }) {
        self.clock = clock; self.schedule = schedule; self.main = main
    }

    func reset() {
        lock.lock(); defer { lock.unlock() }
        generation &+= 1; nextPulse = 0
    }

    func submit(count: Int, rail: Bool, valid: @escaping () -> Bool,
                pulse: @escaping () -> Bool, fallback: @escaping () -> Void) {
        lock.lock(); defer { lock.unlock() }
        guard valid() else { return }
        let token = generation, now = clock()
        for _ in 0..<min(max(count, 0), rail ? 6 : 12) {
            let time = rail ? max(now, nextPulse) : now
            // Bound backlog across repeated submissions, not only within one request.
            if rail && time - now >= 0.168 { break }
            if rail { nextPulse = time + 0.028 }
            schedule(max(0, time - now)) { [weak self] in
                guard let self else { return }
                self.lock.lock(); defer { self.lock.unlock() }
                guard self.generation == token, valid() else { return }
                if !pulse() {
                    self.main { [weak self] in
                        guard let self else { return }
                        self.lock.lock(); defer { self.lock.unlock() }
                        guard self.generation == token, valid() else { return }
                        fallback()
                    }
                }
            }
        }
    }
}
