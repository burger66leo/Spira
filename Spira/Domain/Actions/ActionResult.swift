import Foundation
import SpiraExtensionKit

enum ActionEligibilityIssue: Equatable { case localSetupRequired, actionDisabled }

enum ActionResult: Equatable {
    case eligibility(ActionEligibilityIssue)
    case success
    /// External provider accepted a launch request; completion is not observable.
    case requested
    case suppressed
    case unavailable(String)
    case failed(String)
    /// Native provider diagnostics preserve the reason in machine-readable receipts.
    case providerDiagnostic(status: ActionOutcomeStatus, code: String, message: String)

    var receipt: ActionReceipt {
        switch self {
        case .success: .init(status: .success)
        case .requested: .init(status: .requested)
        case .suppressed: .init(status: .suppressed)
        case .eligibility, .unavailable: .init(status: .unavailable, diagnosticCode: "action.unavailable")
        case .failed: .init(status: .failed, diagnosticCode: "action.failed")
        case .providerDiagnostic(let status, let code, _): .init(status: status, diagnosticCode: code)
        }
    }
}
