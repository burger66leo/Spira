import AppKit
import SpiraExtensionKit

/// Performs system requests; execution policy and eligibility belong to the caller.
enum SystemActionAdapter {
    @MainActor static func request(_ action: SpiraAction, context: ActionContext, valid: @escaping () -> Bool,
                                   runner: CommandProcessRunner, shortcuts: MacOSShortcutService, completion: @escaping (ActionResult) -> Void) {
        guard valid() else { completion(.suppressed); return }
        if case .launchApplication(let id) = action.configuration {
            ApplicationActionExecutor.request(id, valid: valid) { result in
                if result == .requested { TriggerLatency.shared.mark(context.latency, .submitted) }
                completion(result)
            }
        } else if case .macOSShortcut(let name) = action.configuration {
            Task { completion(await shortcuts.execute(name, valid: valid)) }
        } else if case .localCommand(let executable, let arguments, _) = action.configuration {
            Task { guard valid() else { completion(.suppressed); return }; completion(await ProcessActionExecutor.execute(runner, executable: executable, arguments: arguments, timeout: 10, onLaunch: { TriggerLatency.shared.mark(context.latency, .submitted) })) }
        } else if case .shellCommand(let command, let directory) = action.configuration {
            Task { guard valid() else { completion(.suppressed); return }; completion(await ProcessActionExecutor.execute(runner, executable: "/bin/zsh", arguments: ["-lc", command], directory: directory, timeout: 300, onLaunch: { TriggerLatency.shared.mark(context.latency, .submitted) })) }
        } else if case .appleScript(let script) = action.configuration {
            Task { guard valid() else { completion(.suppressed); return }; completion(await ProcessActionExecutor.execute(runner, executable: "/usr/bin/osascript", arguments: ["-e", script], timeout: 300, onLaunch: { TriggerLatency.shared.mark(context.latency, .submitted) })) }
        } else { completion(requestImmediate(action, context: context)) }
    }

    @MainActor private static func requestImmediate(_ action: SpiraAction, context: ActionContext) -> ActionResult {
        switch action.configuration {
        case .keyboardShortcut(let shortcut):
            return KeyboardShortcutExecutor.request(shortcut, targetPID: context.frontmostPID, trace: context.latency)
        case .launchApplication:
            preconditionFailure("Application launch requires its asynchronous request boundary")
        case .openURL(let value):
            guard let url = URL(string: value), NSWorkspace.shared.open(url) else {
                return .failed(String(localized: L10n.System.urlFailed))
            }
            TriggerLatency.shared.mark(context.latency, .submitted)
            return .requested
        case .shellCommand, .appleScript, .macOSShortcut, .localCommand:
            preconditionFailure("Process actions require their asynchronous execution boundary")
        case .raycastCommand(let deeplink):
            let result = RaycastActionExecutor.execute(deeplink)
            if result == .requested { TriggerLatency.shared.mark(context.latency, .submitted) }
            return result
        case .windowCommand, .windowLayout:
            return .unavailable(String(localized: L10n.System.windowUnavailable))
        case .volume, .brightness:
            return .unavailable(String(localized: L10n.System.continuousSessionRequired))
        case .needsLocalSetup:
            return .unavailable(String(localized: L10n.System.localSetupRequired))
        }
    }

    static func captureControl(_ action: SpiraAction) -> Result<ContinuousActionSession.ValueProvider, ContinuousActionSession.Failure> {
        switch action.configuration {
        case .volume:
            guard let target = SystemVolume.captureTarget() else { return .failure(.targetUnavailable) }
            return .success(.init(isAvailable: { target.isAvailable },
                                  read: { target.read() }, write: { target.write($0) }))
        case .brightness:
            let target = DisplayBrightness.captureMainDisplay()
            return .success(.init(targetDescription: .display(isBuiltIn: target.isBuiltIn),
                                  supportsControl: { target.isControlSupported }, isAvailable: { target.isAvailable },
                                  read: { target.read() }, write: { target.write($0) }))
        default: return .failure(.unsupportedAction)
        }
    }
}


/// Owns application target lookup and activation/launch results, never Profile applicability.
@MainActor enum ApplicationActionExecutor {
    struct Dependencies {
        var resolve: (String) -> URL?
        var open: (URL, NSWorkspace.OpenConfiguration, @escaping (Bool) -> Void) -> Void
        static let live = Self(resolve: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) },
            open: { url, configuration, completion in
                NSWorkspace.shared.openApplication(at: url, configuration: configuration) { app, error in
                    DispatchQueue.main.async { completion(app != nil && error == nil) }
                }
            })
    }

    static func request(_ id: String, valid: @escaping () -> Bool, dependencies: Dependencies = .live,
                        completion: @escaping (ActionResult) -> Void) {
        guard valid() else { completion(.suppressed); return }
        guard let url = dependencies.resolve(id) else { completion(.unavailable(String(localized: L10n.System.appNotInstalled))); return }
        guard valid() else { completion(.suppressed); return }
        // Opening a running App sends its normal reopen request as well as activating it.
        // A bare activate() skips that request, leaving Apps with closed/minimized windows
        // without their normal Dock-style window presentation.
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.hides = false
        configuration.createsNewApplicationInstance = false
        dependencies.open(url, configuration) { accepted in
            // Switching the foreground App is intentional; the source Profile may no longer
            // match after handoff. The receipt describes acceptance, not observed focus.
            completion(accepted ? .requested : .failed(String(localized: L10n.System.applicationLaunchFailed)))
        }
    }
}
