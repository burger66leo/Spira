import Foundation
import SpiraExtensionKit

/// Identity allocation occurs only in explicit construction/copy operations.
enum InteractionOwnership {
    typealias AllocateID = () -> String

    static func effectiveActions(_ actions: [SpiraAction], scope: ExecutionScope) throws -> [SpiraAction] {
        try actions.map { original in
            var action = original; action.scope = try action.scope.combined(with: scope); return action
        }
    }

}
