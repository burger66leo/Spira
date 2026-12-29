import Foundation
import Observation

struct SettingsMacOSShortcutCatalog {
    var load: @MainActor () async throws -> [String]
    static let unavailable = Self(load: { throw CocoaError(.featureUnsupported) })
}

/// One editor owns a cancellable scan; refresh invalidates older replies.
@MainActor @Observable final class MacOSShortcutCatalogModel {
    private(set) var names: [String] = []
    private(set) var loaded = false
    private(set) var error: String?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation: UInt64 = 0
    func refresh(_ catalog: SettingsMacOSShortcutCatalog, force: Bool = false) async {
        if !force, let task { await task.value; return }
        cancel()
        let token = generation
        let task = Task { [weak self] in
            do {
                let names = try await catalog.load()
                guard !Task.isCancelled, let self, self.generation == token else { return }
                self.names = names; self.loaded = true; self.task = nil
            } catch {
                guard !Task.isCancelled, let self, self.generation == token else { return }
                self.error = error.localizedDescription; self.loaded = true; self.task = nil
            }
        }
        self.task = task; await task.value
    }
    func cancel() { generation &+= 1; task?.cancel(); task = nil; names = []; loaded = false; error = nil }
    deinit { task?.cancel() }
}
