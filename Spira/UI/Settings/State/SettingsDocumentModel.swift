import Foundation
import Observation

/// One configuration publication and persistence owner for all Settings features.
@MainActor @Observable final class SettingsDocumentModel {
    private(set) var configuration: SpiraConfiguration
    private(set) var loadError: String?
    var message: String?
    private(set) var isSaving = false
    private(set) var unknownRequestID: UUID?
    private var uncertainWriteMatches: ((SpiraConfiguration) -> Bool)?
    private let persistence: SettingsPersistence
    init(persistence: SettingsPersistence) {
        self.persistence = persistence
        configuration = persistence.load(); loadError = persistence.loadError()
    }
    func receive(_ next: SpiraConfiguration, loadError: String?) {
        if configuration != next { configuration = next }
        if self.loadError != loadError { self.loadError = loadError }
    }
    func reload() { receive(persistence.load(), loadError: persistence.loadError()) }
    @discardableResult func perform(_ operations: [GestureConfigurationCommand], previous observed: SpiraConfiguration? = nil,
                                    matches: ((SpiraConfiguration) -> Bool)? = nil) async -> Bool {
        await submit(matches: matches) {
            let previous = observed ?? self.configuration
            guard previous == self.configuration else { throw SettingsDocumentConflict.changed }
            let next = try await self.persistence.configurationAccess.perform(operations, previous, self.persistence.configurationCatalog)
            guard self.configuration == previous || self.configuration == next else { throw SettingsDocumentConflict.changed }
            self.receive(next, loadError: nil)
        }
    }
    func prepare(_ operations: [GestureConfigurationCommand], previous: SpiraConfiguration) async throws -> ConfigurationReview {
        guard unknownRequestID == nil, previous == configuration, loadError == nil else { throw SettingsDocumentConflict.changed }
        return try await persistence.configurationAccess.prepare(operations, previous, persistence.configurationCatalog)
    }
    @discardableResult func confirm(_ review: ConfigurationReview, matches: ((SpiraConfiguration) -> Bool)? = nil) async -> Bool {
        await submit(matches: matches) {
            guard self.configuration == review.prepared.previous else { throw SettingsDocumentConflict.changed }
            let next = try await self.persistence.configurationAccess.confirm(review)
            self.receive(next, loadError: nil)
        }
    }
    @discardableResult func recoverConfiguration(_ action: ConfigurationRecoveryAction) async -> Bool {
        await submit {
            try await self.persistence.recoverConfiguration(action)
            self.reload()
        }
    }
    private func submit(matches: ((SpiraConfiguration) -> Bool)? = nil, _ operation: () async throws -> Void) async -> Bool {
        guard unknownRequestID == nil else { message = String(localized: L10n.Settings.writeOutcomeUnknown); return false }
        guard !isSaving else { message = String(localized: L10n.Settings.settingsChanged); return false }
        isSaving = true; message = nil
        defer { isSaving = false }
        do { try Task.checkCancellation(); try await operation(); message = nil; return true }
        catch let error as SettingsWriteOutcomeUnknown {
            unknownRequestID = error.requestID
            uncertainWriteMatches = matches
            message = String(localized: L10n.Settings.writeOutcomeUnknown)
            return false
        }
        catch SettingsDocumentConflict.changed { message = String(localized: L10n.Settings.settingsChanged); return false }
        catch { message = error.localizedDescription; return false }
    }
    /// An explicit user action reads authoritative state and discards the old
    /// review flow. Ordinary mirror refreshes never acknowledge an unknown write.
    func reviewLatest() async -> Bool {
        guard let requestID = unknownRequestID, !isSaving, let read = persistence.configurationAccess.read else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            let outcome = try await persistence.configurationAccess.writeResult?(requestID)
            guard outcome?.status != .inProgress else { message = String(localized: L10n.Settings.writeOutcomeUnknown); return false }
            let next = try await read()
            receive(next, loadError: persistence.loadError())
            guard loadError == nil else { return false }
            message = nil
            if let matches = uncertainWriteMatches {
                if outcome?.status == .notCommitted {
                    message = outcome?.diagnostic?.localizedDescription ?? String(localized: L10n.Settings.rejectedChange)
                } else if outcome?.status != .committed, !matches(next) {
                    message = String(localized: L10n.Settings.writeOutcomeUnverified)
                }
            }
            unknownRequestID = nil
            uncertainWriteMatches = nil
            return true
        } catch { message = String(localized: L10n.Settings.writeOutcomeUnknown); return false }
    }
    private enum SettingsDocumentConflict: Error { case changed }
}
