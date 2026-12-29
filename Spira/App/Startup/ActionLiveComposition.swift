import AppKit

/// The App owns live execution policy and connects system adapters once.
enum ActionLiveComposition {
    static var policy: ExecutionDecision { ExecutionPolicy.decision(debugModeEnabled: DebugMode.isEnabled) }
    static let processRunner = CommandProcessRunner()
    static let executor = ActionExecutor(dependencies: .init(
        policy: { policy }, request: { action, context, valid, completion in
            SystemActionAdapter.request(action, context: context, valid: valid, runner: processRunner,
                shortcuts: .init(runner: processRunner), completion: completion)
        },
        executeWindow: { request, context, valid, completion in
            NativeWindowActionExecutor.shared.execute(request, context: context, valid: valid,
                completion: completion)
        }, foreground: { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }, foregroundPID: { NSWorkspace.shared.frontmostApplication?.processIdentifier }, captureControl: SystemActionAdapter.captureControl))

    static func captureContext(captureNativeWindow: Bool = false) -> ActionContext {
        let app = NSWorkspace.shared.frontmostApplication
        return .init(frontmostPID: app?.processIdentifier, frontmostBundleIdentifier: app?.bundleIdentifier,
            windowCapture: captureNativeWindow ? app.map {
                NativeWindowActionExecutor.shared.capture(pid: $0.processIdentifier, debugModeEnabled: policy == .suppress)
            } : nil)
    }
}
