#if SPIRA_APP_CLI
import Foundation
import Darwin

/// User-owned command entry only. Never edits shell profiles or the signed App bundle.
enum CLIInstallation {
    static let usage = """
    Usage: spira cli status [--directory PATH] [--json]
           spira cli install [--directory PATH] [--json]
           spira cli uninstall [--directory PATH] [--json]
    Default directory: ~/.local/bin. No sudo or shell profile edits.
    Moving Spira.app requires reinstalling from its new Contents/Helpers/spira path.
    """
    static var commands: [[String: Any]] {
        ["status", "install", "uninstall"].map {
            ["name": "cli." + $0, "arguments": [], "options": ["--directory", "--json"],
             "optionArguments": ["--directory": "PATH"], "requiredOptions": [],
             "scope": $0 == "status" ? "readOnly" : "commandEntry"]
        }
    }
    static func run(_ arguments: [String]) throws {
        if arguments == ["--help"] || arguments == ["help"] { print(usage); return }
        guard let command = arguments.first, ["install", "uninstall", "status"].contains(command) else {
            throw CLIError(code: "cli.unknown_command", path: "cli.command", message: "Choose status, install or uninstall.", status: 2)
        }
        var directory = CommandEntryInstallation.defaultDirectory
        var seen = Set<String>()
        var index = 1
        while index < arguments.count {
            let option = arguments[index]
            guard ["--directory", "--json"].contains(option) else { throw CLIError(code: "cli.unknown_option", path: option, message: "Unknown command-entry option.", status: 2) }
            guard seen.insert(option).inserted else { throw CLIError(code: "cli.duplicate_option", path: option, message: "Duplicate option.", status: 2) }
            if option == "--directory" {
                index += 1
                guard index < arguments.count, !arguments[index].isEmpty, !arguments[index].hasPrefix("-") else { throw CLIError(code: "cli.missing_value", path: option, message: "--directory requires PATH.", status: 2) }
                directory = URL(fileURLWithPath: (arguments[index] as NSString).expandingTildeInPath)
            }
            index += 1
        }
        directory = BundledCLI.canonical(directory)
        let context = try BundledCLI.current()
        guard directory.path != context.app.path, !directory.path.hasPrefix(context.app.path + "/") else {
            throw CLIError(code: "cli.invalid_directory", path: directory.path, message: "Command entries must be outside Spira.app.")
        }
        let installation = CommandEntryInstallation(executable: context.executable, directory: directory)
        let status: CommandEntryInstallation.Status
        do {
            if command == "status" {
                status = try seen.contains("--directory") ? installation.status() : installation.discover()
            } else {
                status = try installation.perform(command == "install" ? .install : .uninstall, discover: !seen.contains("--directory"))
            }
        } catch let error as CommandEntryInstallation.Failure {
            throw CLIError(code: error.code, path: error.path, message: error.message)
        }
        var result = AuthorCLI.result(command: "cli." + command)
        result["entry"] = status.entry
        result["target"] = status.target.map { $0 as Any } ?? NSNull()
        result["installed"] = status.installed
        result["targetAvailable"] = status.targetAvailable
        result["effectiveOnPATH"] = status.effectiveOnPATH
        let pathDirectory = URL(fileURLWithPath: status.entry).deletingLastPathComponent().path
        result["pathDirectory"] = pathDirectory
        result["installationState"] = status.state.rawValue
        result["manager"] = status.manager.rawValue
        result["canInstall"] = status.canInstall
        if seen.contains("--json") { CLIOutput.write(result) }
        else {
            print("Command entry: \(status.entry)\nInstalled: \(status.installed); target available: \(result["targetAvailable"]!)\nEffective on PATH: \(result["effectiveOnPATH"]!)\nNo shell profile was changed. Add \(pathDirectory) to PATH if needed.")
        }
    }
}
#endif
