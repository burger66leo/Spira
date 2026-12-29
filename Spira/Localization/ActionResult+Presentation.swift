import Foundation

extension ActionEligibilityIssue {
    var message: String {
        switch self {
        case .localSetupRequired: String(localized: L10n.System.localSetupRequired)
        case .actionDisabled: String(localized: L10n.System.actionDisabled)
        }
    }
}

extension ActionResult {
    var errorMessage: String? {
        switch self {
        case .eligibility(let issue): issue.message
        case .unavailable(let message), .failed(let message): message
        case .success, .requested, .suppressed: nil
        case .providerDiagnostic(_, _, let message): message
        }
    }
}
