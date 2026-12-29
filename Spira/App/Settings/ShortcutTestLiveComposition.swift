import AppKit

/// Platform capture stays at the live composition boundary; the test coordinator is inert by default.
extension ShortcutTestService {
    static func live() -> ShortcutTestService {
        guard !RuntimeEnvironment.isPreviewHost,
              let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              !(app.bundleIdentifier?.hasPrefix("tw.com.prizm.spira") ?? true), !app.isTerminated else { return .init() }
        return .init(targetName: app.localizedName ?? app.bundleIdentifier, suppressed: { DebugMode.isEnabled },
            permitted: { !app.isTerminated && AXIsProcessTrusted() }, activate: {
                guard !app.isTerminated, app.activate(options: []) else { return false }
                for _ in 0..<20 {
                    guard !app.isTerminated, !Task.isCancelled else { return false }
                    if NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier { return true }
                    do { try await Task.sleep(for: .milliseconds(50)) } catch { return false }
                }
                return false
            }, send: { shortcut in
                guard !app.isTerminated, NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else { return .unavailable }
                let action = SpiraAction(name: "Shortcut test", icon: "keyboard", configuration: .keyboardShortcut(shortcut))
                return await withCheckedContinuation { continuation in
                    ActionLiveComposition.executor.execute(action, context: .init(frontmostPID: app.processIdentifier,
                        frontmostBundleIdentifier: app.bundleIdentifier), valid: { !app.isTerminated }) { result in
                        let outcome: ShortcutTestResult
                        switch result {
                        case .success, .requested: outcome = .sent
                        case .suppressed: outcome = .suppressed
                        case .eligibility, .unavailable: outcome = .unavailable
                        case .failed, .providerDiagnostic: outcome = .failed
                        }
                        continuation.resume(returning: outcome)
                    }
                }
            })
    }
}
