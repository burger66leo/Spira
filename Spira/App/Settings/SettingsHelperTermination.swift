import AppKit

/// App-owned termination policy; the helper owns its child-process cleanup.
@MainActor enum SettingsHelperTermination {
    // The watcher is separate from the quitting App. A timeout must never reopen
    // an App whose old input owner is still alive. Positional arguments avoid shell interpolation.
    static let relaunchScript = #"i=0; while kill -0 "$2" 2>/dev/null && [ "$i" -lt "$3" ]; do sleep "$4"; i=$((i+1)); done; if kill -0 "$2" 2>/dev/null; then exit 1; fi; exec "$5" "$1""#

    struct Target {
        let isTerminated: () -> Bool
        let terminate: () -> Void
        let forceTerminate: () -> Void
        static func live(_ app: NSRunningApplication) -> Self {
            .init(isTerminated: { app.isTerminated }, terminate: { _ = app.terminate() },
                  forceTerminate: { _ = app.forceTerminate() })
        }
    }
    static func waitForExit(_ target: Target, grace: TimeInterval = 5,
                            now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                            pause: () async -> Void = { try? await Task.sleep(for: .milliseconds(25)) }) async {
        guard !target.isTerminated() else { return }
        target.terminate()
        let deadline = now() + grace
        while !target.isTerminated(), now() < deadline { await pause() }
        guard !target.isTerminated() else { return }
        target.forceTerminate()
        let forcedDeadline = now() + 2
        while !target.isTerminated(), now() < forcedDeadline { await pause() }
    }
}
