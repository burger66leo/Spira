import Foundation
import Observation

/// UI state only. Live command-entry IO is injected by Settings composition.
@MainActor @Observable final class CommandLineToolsModel {
    enum State { case notInstalled, installed, needsAttention }
    enum Manager { case spira, homebrew, external, none }
    struct Value {
        var state: State = .notInstalled
        var manager: Manager = .none
        var entry: String = ""
        var canInstall = true
        var pathCommand: String?
    }
    private(set) var value: Value
    private(set) var busy = false
    private(set) var failed = false
    private(set) var copied = false
    private(set) var copiedVersion = false
    @ObservationIgnored private let perform: ((Bool) async throws -> Value)?
    @ObservationIgnored private let copy: (String) -> Void

    init(value: Value = .init(), perform: ((Bool) async throws -> Value)? = nil, copy: @escaping (String) -> Void = { _ in }) {
        self.value = value; self.perform = perform; self.copy = copy
    }
    func refresh() async { await run(install: false) }
    func install() async { await run(install: true) }
    private func run(install: Bool) async {
        guard !busy, let perform else { return }
        busy = true; failed = false; copied = false; copiedVersion = false
        defer { busy = false }
        do { value = try await perform(install) }
        catch { failed = true; value.state = .needsAttention; value.canInstall = false }
    }
    func copyVersion() {
        guard !busy, value.state == .installed else { return }
        copy("spira version"); copiedVersion = true
    }
    func copyPath() {
        guard let command = value.pathCommand else { return }
        copy(command); copied = true
    }
}
