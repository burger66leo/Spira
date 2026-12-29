import Foundation
import Observation

/// Serializes live edits and coalesces pending input; each visit owns only its feedback.
@MainActor @Observable final class ActionEditingSession {
    private(set) var draft: SpiraAction?
    private(set) var isSaving = false
    private(set) var rejected = false
    private var visit: UUID?
    private var actionID: String?
    private var batch: Batch?

    private final class Batch {
        var pending: SpiraAction?
        var task: Task<Void, Never>?
        init(_ action: SpiraAction) { pending = action }
    }

    func enter(_ action: SpiraAction) {
        visit = UUID(); actionID = action.id; batch = nil
        draft = nil; isSaving = false; rejected = false
    }
    func leave() {
        visit = nil; actionID = nil; batch = nil
        draft = nil; isSaving = false; rejected = false
    }
    @discardableResult func edit(_ next: SpiraAction,
                                save: @escaping @MainActor (SpiraAction) async -> Bool) -> Task<Void, Never>? {
        guard let token = visit, next.id == actionID else { return nil }
        draft = next; rejected = false
        if let batch {
            batch.pending = next
            return batch.task
        }
        let batch = Batch(next)
        self.batch = batch; isSaving = true
        let task = Task { @MainActor in
            // Accepted edits finish even after departure; a newer visit has a separate batch.
            while let candidate = batch.pending {
                batch.pending = nil
                let success = await save(candidate)
                guard visit == token else { continue }
                if batch.pending == nil {
                    rejected = !success
                    if success { draft = nil }
                }
            }
            if visit == token { self.batch = nil; isSaving = false }
            batch.task = nil
        }
        batch.task = task
        return task
    }
}
