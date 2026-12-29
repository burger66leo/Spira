import Foundation
import Observation

/// Owns one visible visit's submission feedback and completion, never persistence or input coalescing.
@MainActor @Observable final class SettingsSubmissionLifecycle {
    enum Failure: Equatable { case validation, persistence, unknown(UUID) }
    private(set) var isSaving = false
    private(set) var failure: Failure?
    var rejected: Bool { failure != nil }
    private var visit: UUID?

    func enter() { visit = UUID(); isSaving = false; failure = nil }
    func leave() { visit = nil; isSaving = false; failure = nil }
    func clearFeedback() { if case .unknown? = failure { return }; failure = nil }
    func rejectValidation() { failure = .validation }

    private func begin() -> UUID? {
        guard let token = visit, !isSaving else { return nil }
        if case .unknown? = failure { return nil }
        isSaving = true; failure = nil
        return token
    }
    @discardableResult func apply(_ apply: @MainActor () async -> Bool,
                                  finished: @MainActor () async -> Void = {}) async -> Bool {
        guard let token = begin() else { return false }
        return await complete(token, apply: apply, finished: finished)
    }
    @discardableResult func submit(apply: @escaping @MainActor () async -> Bool,
                                  finished: @escaping @MainActor () async -> Void,
                                  unknown: @escaping @MainActor () -> UUID? = { nil }) -> Task<Bool, Never>? {
        // Admission is synchronous, so a second click cannot race the scheduled task.
        guard let token = begin() else { return nil }
        return Task { @MainActor in
            await complete(token, apply: apply, finished: finished, unknown: unknown)
        }
    }
    private func complete(_ token: UUID, apply: @MainActor () async -> Bool,
                          finished: @MainActor () async -> Void,
                          unknown: @MainActor () -> UUID? = { nil }) async -> Bool {
        // Accepted persistence finishes even after departure; its owner decides publication.
        let success = await apply()
        guard visit == token else { return false }
        isSaving = false
        guard !Task.isCancelled else { return false }
        failure = success ? nil : unknown().map(Failure.unknown) ?? .persistence
        // Keep completion inline and check the visit before invoking it.
        if success { await finished() }
        return success
    }
}
