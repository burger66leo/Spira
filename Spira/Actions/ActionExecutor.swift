import Foundation
import SpiraExtensionKit

/// Applies eligibility and delegates requests through injected system boundaries.
final class ActionExecutor {
    enum ContinuousStartFailure: Error, Equatable {
        case suppressed, actionDisabled, localSetupRequired
        case control(ContinuousActionSession.Failure)
    }
    struct Dependencies {
        let policy: () -> ExecutionDecision
        let request: @MainActor (SpiraAction, ActionContext, @escaping () -> Bool, @escaping (ActionResult) -> Void) -> Void
        let executeWindow: @MainActor (NativeWindowRequest, ActionContext, @escaping () -> Bool, @escaping (ActionResult) -> Void) -> Void
        var foreground: () -> String? = { nil }
        var foregroundPID: () -> pid_t? = { nil }
        let captureControl: (SpiraAction) -> Result<ContinuousActionSession.ValueProvider, ContinuousActionSession.Failure>
    }
    private let dependencies: Dependencies
    init(dependencies: Dependencies) { self.dependencies = dependencies }

    @MainActor func execute(_ action: SpiraAction, context: ActionContext, valid: @escaping () -> Bool,
                 completion: @escaping (ActionResult) -> Void) {
        TriggerLatency.shared.mark(context.latency, .eligibility)
        // Keep this closure alive for the window worker's checks before every write.
        let permitted = { [dependencies] in valid() && dependencies.policy() == .run
            && ExecutionPolicy.allowsScope(action.scope, capturedBundle: context.frontmostBundleIdentifier,
                capturedPID: context.frontmostPID, foregroundBundle: dependencies.foreground(), foregroundPID: dependencies.foregroundPID()) }
        guard permitted() else { completion(.suppressed); return }
        guard action.isConfigured else { completion(.eligibility(.localSetupRequired)); return }
        guard action.isEnabled else { completion(.eligibility(.actionDisabled)); return }
        TriggerLatency.shared.mark(context.latency, .providerBegin, route: action.type.rawValue)
        let completion: (ActionResult) -> Void = { result in
            TriggerLatency.shared.mark(context.latency, .result, outcome: result.receipt.status.rawValue)
            completion(result)
        }
        if let command = action.configuration.nativeWindowRequest {
            dependencies.executeWindow(command, context, permitted, completion)
        } else { dependencies.request(action, context, permitted, completion) }
    }

    func beginContinuous(_ action: SpiraAction, context: ActionContext? = nil, valueMapping: ExtensionValueMapping? = nil,
                         valid: () -> Bool) -> Result<ContinuousActionSession, ContinuousStartFailure> {
        func permitted() -> Bool {
            valid() && dependencies.policy() == .run
                && ExecutionPolicy.allowsScope(action.scope, capturedBundle: context?.frontmostBundleIdentifier,
                    capturedPID: context?.frontmostPID, foregroundBundle: dependencies.foreground(), foregroundPID: dependencies.foregroundPID())
        }
        guard permitted() else { return .failure(.suppressed) }
        guard action.isConfigured else { return .failure(.localSetupRequired) }
        guard action.isEnabled else { return .failure(.actionDisabled) }
        switch action.configuration {
        case .volume, .brightness: break
        default: return .failure(.control(.unsupportedAction))
        }
        let provider = dependencies.captureControl(action)
        guard permitted() else { return .failure(.suppressed) }
        return provider.flatMap { provider in
            ContinuousActionSession.start(action: action, valueMapping: valueMapping, provider: provider)
        }.mapError { .control($0) }
    }
}
