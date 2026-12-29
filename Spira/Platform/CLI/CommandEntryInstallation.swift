import Foundation
import Darwin

/// Shared bounded command-entry IO for the bundled CLI and Settings composition.
/// It never edits shell profiles, executes discovered commands or takes over external entries.
struct CommandEntryInstallation: Sendable {
    static let bundleIdentifier = "tw.com.prizm.spira"
    struct Failure: Error, Sendable {
        let code: String
        let path: String
        let message: String
    }
    enum Manager: String, Sendable { case spira, homebrew, external, none }
    enum State: String, Sendable { case notInstalled, installed, needsAttention }
    struct Status: Sendable {
        let entry: String
        let target: String?
        let installed: Bool
        let targetAvailable: Bool
        let effectiveOnPATH: Bool
        let manager: Manager
        let state: State
        let canInstall: Bool
    }
    private struct Receipt: Codable {
        var schemaVersion = 1
        var bundleIdentifier = CommandEntryInstallation.bundleIdentifier
        var targets: [String]
    }
    let executable: URL
    let directory: URL
    // Explicit prefixes make discovery testable without consulting a shell or running brew.
    var homebrewPrefixes: [URL] = [URL(fileURLWithPath: "/opt/homebrew"), URL(fileURLWithPath: "/usr/local")]
    private var manager: FileManager { .default }
    private var entry: URL { directory.appendingPathComponent("spira") }
    private var receiptURL: URL { directory.appendingPathComponent(".spira-cli.json") }
    static var defaultDirectory: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin") }
    private func link() -> String? {
        guard let target = try? manager.destinationOfSymbolicLink(atPath: entry.path) else { return nil }
        return Self.canonical(target.hasPrefix("/") ? URL(fileURLWithPath: target) : directory.appendingPathComponent(target)).path
    }
    private func readReceipt() throws -> Receipt? {
        guard manager.fileExists(atPath: receiptURL.path) || (try? manager.destinationOfSymbolicLink(atPath: receiptURL.path)) != nil else { return nil }
        guard (try? manager.destinationOfSymbolicLink(atPath: receiptURL.path)) == nil,
              let value = try? JSONDecoder().decode(Receipt.self, from: Data(contentsOf: receiptURL)),
              value.schemaVersion == 1, value.bundleIdentifier == Self.bundleIdentifier,
              !value.targets.isEmpty,
              value.targets.allSatisfy({ $0.hasPrefix("/") && $0.hasSuffix(".app/Contents/Helpers/spira") }) else {
            throw Failure(code: "cli.invalid_installation", path: receiptURL.path, message: "Command-entry ownership record is invalid; nothing was replaced.")
        }
        return value
    }
    private func owns(_ target: String, _ receipt: Receipt?) -> Bool { receipt?.targets.contains(target) == true && !isHomebrew(target: target) }
    private func conflict() -> Failure { Failure(code: "cli.command_conflict", path: entry.path, message: "A different command owns this path; nothing was replaced.") }

    func status(path: String = ProcessInfo.processInfo.environment["PATH"] ?? "") throws -> Status {
        let receipt = try readReceipt()
        let target = link()
        let exists = target != nil || manager.fileExists(atPath: entry.path)
        let available = target.map { manager.isExecutableFile(atPath: $0) && Self.isSpiraExecutable(URL(fileURLWithPath: $0)) } ?? false
        let current = target == executable.path && available
        let ownership: Manager = target.map { isHomebrew(target: $0) ? .homebrew : (owns($0, receipt) ? .spira : .external) } ?? (exists ? .external : .none)
        let effective = path.split(separator: ":", omittingEmptySubsequences: false)
            .map { URL(fileURLWithPath: $0.isEmpty ? manager.currentDirectoryPath : String($0)).appendingPathComponent("spira") }
            .first { manager.isExecutableFile(atPath: $0.path) }
        return Status(entry: entry.path, target: target, installed: current, targetAvailable: available,
            effectiveOnPATH: effective.map { Self.canonical($0).path == executable.path } ?? false,
            manager: ownership, state: current ? .installed : (exists || receipt != nil ? .needsAttention : .notInstalled),
            canInstall: !exists || ownership == .spira)
    }

    /// The GUI does not know a terminal's PATH. Scan only known directories plus its own PATH.
    /// The default destination is checked first; a conflict there must stay visible.
    func discover(path: String = ProcessInfo.processInfo.environment["PATH"] ?? "") throws -> Status {
        let local = try status(path: path)
        if local.state != .notInstalled { return local }
        let candidates = homebrewPrefixes.map { $0.appendingPathComponent("bin") }
            + path.split(separator: ":").map { URL(fileURLWithPath: String($0)) }
        var visited: Set<String> = [directory.path]
        var attention: Status?
        for candidate in candidates {
            let candidate = Self.canonical(candidate)
            guard visited.insert(candidate.path).inserted else { continue }
            let installation = Self(executable: executable, directory: candidate, homebrewPrefixes: homebrewPrefixes)
            let value = try installation.status(path: path)
            if value.state == .installed { return value }
            if value.state == .needsAttention && attention == nil { attention = value }
        }
        return attention ?? local
    }

    enum Change: Sendable { case install, uninstall }

    /// Default operations honor discovered external installers; explicit directories stay isolated.
    func perform(_ command: Change, discover: Bool) throws -> Status {
        let existing = try discover ? self.discover() : status()
        if discover, command == .install, existing.state == .installed, existing.manager != .spira {
            return existing
        }
        if discover, existing.entry != entry.path, existing.state != .notInstalled {
            guard command == .install, existing.state == .installed else {
                throw Failure(code: "cli.command_conflict", path: existing.entry, message: "An external command entry must be managed by its installer.")
            }
            return existing
        }
        try change(command)
        return try discover ? self.discover() : status()
    }


    private func change(_ command: Change) throws {
        let app = Self.canonical(executable).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        guard directory.path != app.path, !directory.path.hasPrefix(app.path + "/") else {
            throw Failure(code: "cli.invalid_directory", path: directory.path, message: "Command entries must be outside Spira.app.")
        }
        func checkOwnership() throws -> (Receipt?, String?) {
            let receipt = try readReceipt()
            let target = link()
            if let target { guard owns(target, receipt) else { throw conflict() } }
            else if manager.fileExists(atPath: entry.path) { throw conflict() }
            return (receipt, target)
        }
        // Reject external ownership before creating even a lock file in its directory.
        _ = try checkOwnership()
        func change() throws {
            let (receipt, target) = try checkOwnership()
            if command == .install {
                // Retain both targets until the new link is created, so interrupted moves can be retried.
                let pending = Receipt(targets: Array(Set((receipt?.targets ?? []) + [executable.path])).sorted())
                try JSONEncoder().encode(pending).write(to: receiptURL, options: .atomic)
                if target != executable.path {
                    if target != nil { try manager.removeItem(at: entry) }
                    try manager.createSymbolicLink(at: entry, withDestinationURL: executable)
                }
                try JSONEncoder().encode(Receipt(targets: [executable.path])).write(to: receiptURL, options: .atomic)
            } else {
                if target != nil { try manager.removeItem(at: entry) }
                if receipt != nil { try manager.removeItem(at: receiptURL) }
            }
        }
        do {
            if command == .install { try manager.createDirectory(at: directory, withIntermediateDirectories: true) }
            if manager.fileExists(atPath: directory.path) {
                let lock = directory.appendingPathComponent(".spira-cli.lock")
                let descriptor = open(lock.path, O_CREAT | O_RDWR | O_NOFOLLOW, S_IRUSR | S_IWUSR)
                guard descriptor >= 0 else { throw Failure(code: "cli.installation_lock", path: lock.path, message: "Cannot lock command entry.") }
                defer { flock(descriptor, LOCK_UN); close(descriptor) }
                guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else { throw Failure(code: "cli.installation_lock", path: lock.path, message: "Cannot lock command entry.") }
                try change()
            }
        }
    }

    private func isHomebrew(target: String) -> Bool {
        for prefix in homebrewPrefixes where Self.canonical(prefix.appendingPathComponent("bin")).path == directory.path {
            let receipt = prefix.appendingPathComponent("Caskroom/spira/.metadata/INSTALL_RECEIPT.json")
            guard let data = try? Data(contentsOf: receipt),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let artifacts = json["uninstall_artifacts"] as? [[String: Any]] else { continue }
            if artifacts.contains(where: { artifact in
                guard let paths = artifact["binary"] as? [String] else { return false }
                return paths.contains { Self.canonical(URL(fileURLWithPath: $0)).path == target }
            }) { return true }
        }
        return false
    }

    static func isSpiraExecutable(_ executable: URL) -> Bool {
        let app = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        guard app.pathExtension == "app", executable.path == app.appendingPathComponent("Contents/Helpers/spira").path,
              let data = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return false }
        return info["CFBundleIdentifier"] as? String == bundleIdentifier
    }

    static func canonical(_ url: URL) -> URL {
        let normalized = url.standardizedFileURL
        if let path = realpath(normalized.path, nil) {
            defer { free(path) }
            return URL(fileURLWithPath: String(cString: path))
        }
        let parent = normalized.deletingLastPathComponent()
        guard parent.path != normalized.path else { return normalized }
        return canonical(parent).appendingPathComponent(normalized.lastPathComponent)
    }
}
