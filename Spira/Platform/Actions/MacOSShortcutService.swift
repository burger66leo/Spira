import Foundation

/// Exact Shortcut names remain Action targets; catalog ownership is independent of Profile scope.
@MainActor struct MacOSShortcutService {
    struct Dependencies {
        let load: () async throws -> [String]
        let run: (String) async -> ActionResult
    }
    let dependencies: Dependencies
    init(dependencies: Dependencies) { self.dependencies = dependencies }
    init(runner: CommandProcessRunner) {
        dependencies = .init(load: {
            try await Self.loadCatalog {
                try await runner.run("/usr/bin/shortcuts", arguments: ["list"], timeout: 15)
            }
        }, run: { name in
            await ProcessActionExecutor.execute(runner, executable: "/usr/bin/shortcuts", arguments: ["run", name], timeout: 300)
        })
    }
    static func loadCatalog(_ request: () async throws -> CommandProcessRunner.Output) async throws -> [String] {
        let output: CommandProcessRunner.Output
        do { output = try await request() }
        catch is CancellationError { throw CancellationError() }
        catch CommandProcessRunner.Failure.cancelled { throw CancellationError() }
        catch let failure as CommandProcessRunner.Failure { throw ShortcutServiceFailure.process(failure) }
        guard output.status == 0 else {
            throw ShortcutServiceFailure.exit(output.status, String(output.stderr.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1024)))
        }
        guard !output.truncated else { throw ShortcutServiceFailure.truncated }
        return output.stdout.components(separatedBy: .newlines).filter { !$0.isEmpty }
    }
    func load() async throws -> [String] { try await dependencies.load() }
    func execute(_ name: String, valid: @escaping () -> Bool) async -> ActionResult {
        guard valid() else { return .suppressed }
        do {
            let names = try await load()
            guard valid() else { return .suppressed }
            let matches = names.filter { $0 == name }.count
            guard matches == 1 else {
                return .unavailable(String(localized: matches == 0 ? L10n.System.macOSShortcutMissing : L10n.System.macOSShortcutAmbiguous))
            }
            return await dependencies.run(name)
        } catch is CancellationError { return .suppressed }
        catch let failure as ShortcutServiceFailure { return failure.outcome }
        catch { return ProcessActionExecutor.failure(error) }
    }
}

enum ShortcutServiceFailure: Error, LocalizedError {
    case process(CommandProcessRunner.Failure), exit(Int32, String), truncated
    var outcome: ActionResult {
        switch self {
        case .process(let failure): return ProcessActionExecutor.failure(failure)
        case .exit(let status, let detail):
            return .providerDiagnostic(status: .failed, code: "shortcuts.catalog.exit.\(status)",
                message: String(localized: L10n.System.macOSShortcutCatalogExitFailed) + (detail.isEmpty ? "" : "\n" + detail))
        case .truncated:
            return .providerDiagnostic(status: .failed, code: "shortcuts.catalog.truncated", message: String(localized: L10n.System.macOSShortcutCatalogTruncated))
        }
    }
    var errorDescription: String? { outcome.errorMessage }
}
