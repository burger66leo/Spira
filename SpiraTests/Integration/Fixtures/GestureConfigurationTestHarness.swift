// Test-only adapter for pure parameter/store cases; no listener or product entrypoint.
import Foundation
import SpiraExtensionKit

/// Validation, revision checks and persistence share the same store as Settings.
final class GestureConfigurationTestHarness {
    let store: ConfigurationStore
    init(store: ConfigurationStore) { self.store = store }

    func handle(_ request: ConfigurationControlRequest) -> ConfigurationControlResponse {
        do {
            let snapshot = try store.read()
            let current = snapshot.configuration
            if snapshot.loadError != nil {
                throw ConfigurationControlDiagnostic(code: "configuration_unavailable", message: "Resolve the configuration load error in Spira before using configuration commands.")
            }
            let currentData = snapshot.data
            let revision = snapshot.revision
            guard request.deadline > Date() else {
                throw ConfigurationControlDiagnostic(code: "request_expired", message: "The request expired before processing.")
            }
            switch request.operation {
            case .describeGesture, .tuneGesture:
                guard let target = request.gesture else {
                    throw ConfigurationControlDiagnostic(code: "gesture_target_required", path: "/gesture", message: "Supply a profile ID and edge.")
                }
                if request.operation == .describeGesture {
                    guard !target.hasEditPayload, !target.preview else {
                        throw ConfigurationControlDiagnostic(code: "unexpected_parameters", path: "/gesture", message: "Describe accepts only profile and edge.")
                    }
                    return .init(id: request.id, success: true, revision: revision,
                        gesture: try GestureConfigurationService.describe(target, in: current))
                }
                if !target.preview || request.expectedRevision != nil {
                    guard let expected = request.expectedRevision else {
                        throw ConfigurationControlDiagnostic(code: "revision_required", path: "/expectedRevision", message: "Mutation requires the revision returned by describe or preview.")
                    }
                    guard expected == revision else {
                        throw ConfigurationControlDiagnostic(code: "stale_revision", path: "/expectedRevision", message: "Configuration changed. Describe it again before applying.")
                    }
                }
                let operations = try GestureConfigurationService.commands(target, in: current)
                let prepared = try store.configurationEngine.prepare(operations, revision: revision)
                if !target.preview {
                    do { _ = try store.configurationEngine.commit(prepared) }
                    catch ConfigurationStorageError.conflict {
                        throw ConfigurationControlDiagnostic(code: "stale_revision", path: "/expectedRevision", message: "Configuration changed during the operation.")
                    }
                }
                return .init(id: request.id, success: true, revision: target.preview ? revision : prepared.candidateRevision, changedPaths: prepared.changedPaths,
                    gesture: try GestureConfigurationService.describe(target, in: prepared.candidate))
            case .read:
                return .init(id: request.id, success: true, revision: revision, configuration: currentData)
            case .export:
                throw ConfigurationControlDiagnostic(code: "unknown_command", message: "Use the private configuration backup command.")
            case .diff, .apply:
                guard let data = request.configuration, data.count <= ConfigurationDocumentLimit.maximumBytes else {
                    throw ConfigurationControlDiagnostic(code: "invalid_configuration_input", path: "/configuration", message: "Supply a configuration JSON document of at most 2 MB.")
                }
                let prepared: PreparedConfiguration
                do { prepared = try store.configurationEngine.prepare([.replaceDocument(data)], revision: revision) }
                catch let error as DecodingError {
                    throw ConfigurationControlDiagnostic(code: "configuration_decode_failed", path: decodingPath(error), message: error.localizedDescription)
                } catch {
                    throw ConfigurationControlDiagnostic(code: "configuration_invalid", path: "/configuration", message: error.localizedDescription)
                }
                let changes = prepared.changedPaths
                if request.operation == .diff {
                    return .init(id: request.id, success: true, revision: revision, changedPaths: changes)
                }
                guard let expected = request.expectedRevision, !expected.isEmpty else {
                    throw ConfigurationControlDiagnostic(code: "revision_required", path: "/expectedRevision", message: "Apply requires the revision returned by read or diff.")
                }
                guard expected == revision else {
                    throw ConfigurationControlDiagnostic(code: "stale_revision", path: "/expectedRevision", message: "Configuration changed. Read it again before applying.")
                }
                do { _ = try store.configurationEngine.commit(prepared) }
                catch ConfigurationStorageError.conflict {
                    throw ConfigurationControlDiagnostic(code: "stale_revision", path: "/expectedRevision", message: "Configuration changed during apply.")
                }
                return .init(id: request.id, success: true, revision: prepared.candidateRevision, changedPaths: changes)
            }
        } catch {
            let diagnostic: ConfigurationControlDiagnostic
            if let native = error as? ConfigurationControlDiagnostic { diagnostic = native }
            else if let sdk = error as? ExtensionDiagnostic {
                diagnostic = .init(code: sdk.code, path: sdk.path.replacingOccurrences(of: ".", with: "/"), message: sdk.message)
            } else { diagnostic = .init(code: "configuration_operation_failed", message: error.localizedDescription) }
            return .init(id: request.id, success: false, diagnostic: diagnostic)
        }
    }

    private func decodingPath(_ error: Error) -> String {
        let context: DecodingError.Context
        switch error {
        case DecodingError.keyNotFound(_, let c), DecodingError.typeMismatch(_, let c),
             DecodingError.valueNotFound(_, let c), DecodingError.dataCorrupted(let c): context = c
        default: return "/configuration"
        }
        return "/configuration/" + context.codingPath.map { $0.stringValue }.joined(separator: "/")
    }
}
