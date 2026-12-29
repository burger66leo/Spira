import Foundation

/// Maps completed child-process results to Action feedback; never chooses Profile applicability.
@MainActor enum ProcessActionExecutor {
    static func execute(_ runner: CommandProcessRunner, executable: String, arguments: [String], directory: String? = nil,
                        timeout: TimeInterval, onLaunch: @escaping () -> Void = {}) async -> ActionResult {
        do {
            let output = try await runner.run(executable, arguments: arguments, directory: directory, timeout: timeout, onLaunch: onLaunch)
            if output.status == 0 { return .success }
            let detail = String(output.stderr.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1024))
            return .providerDiagnostic(status: .failed, code: "process.exit.\(output.status)",
                message: String(localized: L10n.System.processFailed) + (detail.isEmpty ? "" : "\n" + detail))
        } catch { return failure(error) }
    }
    nonisolated static func failure(_ error: Error) -> ActionResult {
        if error is CancellationError { return .suppressed }
        if let failure = error as? CommandProcessRunner.Failure {
            switch failure {
            case .cancelled: return .suppressed
            case .timedOut: return .providerDiagnostic(status: .failed, code: "process.timeout", message: String(localized: L10n.System.processTimedOut))
            case .busy: return .providerDiagnostic(status: .unavailable, code: "process.busy", message: String(localized: L10n.System.processBusy))
            case .launch(let detail): return .providerDiagnostic(status: .failed, code: "process.launch", message: String(localized: L10n.System.processFailed) + "\n" + detail)
            }
        }
        return .failed(error.localizedDescription)
    }
}
