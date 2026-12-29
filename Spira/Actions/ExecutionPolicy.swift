import Foundation
import SpiraExtensionKit

enum ExecutionDecision: Equatable {
    case run
    case suppress
}

enum ExecutionPolicy {
    static func allowsScope(_ scope: ExecutionScope, capturedBundle: String?, capturedPID: pid_t?, foregroundBundle: String?, foregroundPID: pid_t?) -> Bool {
        scope.allows(foreground: capturedBundle) && scope.allows(foreground: foregroundBundle)
            && (scope == .universal || (capturedPID != nil && capturedPID == foregroundPID))
    }

    static func decision(debugModeEnabled: Bool) -> ExecutionDecision {
        debugModeEnabled ? .suppress : .run
    }
}
