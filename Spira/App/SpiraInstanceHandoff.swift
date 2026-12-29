import AppKit
import OSLog

@MainActor enum SpiraInstanceHandoff {
    static func claimInputOwnership() async -> Bool {
        let current = NSRunningApplication.current
        guard let bundleID = Bundle.main.bundleIdentifier else { return true }
        var apps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { !$0.isTerminated }
        if !apps.contains(where: { $0.processIdentifier == current.processIdentifier }) { apps.append(current) }
        let candidates = apps.map {
            SpiraInstancePolicy.Instance(pid: $0.processIdentifier, launchedAt: $0.launchDate ?? .distantPast)
        }
        guard SpiraInstancePolicy.winner(in: candidates) == current.processIdentifier else { return false }
        let previous = apps.filter { $0.processIdentifier != current.processIdentifier }
        guard !previous.isEmpty else { return true }
        let logger = Logger(subsystem: bundleID, category: "Runtime")
        for app in previous {
            logger.notice("Requesting previous input owner to quit: \(app.processIdentifier)")
            _ = app.terminate()
        }
        // Do not attach sensors or an event tap while an older owner is still active.
        // Sparkle may finish an install-on-quit transaction before the owner exits.
        // Match the explicit relaunch wait rather than cancelling startup after 2s.
        for _ in 0..<500 {
            guard !Task.isCancelled else { return false }
            if previous.allSatisfy(\.isTerminated) { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        logger.error("Previous input owner did not exit; duplicate startup cancelled")
        return false
    }
}
