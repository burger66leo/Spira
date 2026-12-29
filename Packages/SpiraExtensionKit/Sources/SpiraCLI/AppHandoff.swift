#if SPIRA_APP_CLI
import AppKit
import SpiraExtensionKit
import SpiraExtensionIO

/// Launch Services handoff only. A successful request is never an import/apply receipt.
enum AppHandoff {
    static let usage = """
    Usage: spira app open [--json]
           spira app review PACKAGE.json [--json]
    Opens the containing App. Review opens source review; it never saves or applies settings.
    Success means Launch Services accepted the request, not that review or import completed.
    """
    static var commands: [[String: Any]] {
        ["open", "review"].map {
            ["name": "app." + $0, "arguments": $0 == "review" ? ["PACKAGE.json"] : [],
             "options": ["--json"], "requiredOptions": [], "scope": "appHandoff"]
        }
    }
    static func run(_ arguments: [String]) throws {
        if arguments == ["--help"] || arguments == ["help"] { print(usage); return }
        guard let command = arguments.first, ["open", "review"].contains(command) else {
            throw CLIError(code: "cli.unknown_command", path: "app.command", message: "Choose open or review.", status: 2)
        }
        let tokens = Array(arguments.dropFirst())
        guard tokens.filter({ $0 == "--json" }).count <= 1 else {
            throw CLIError(code: "cli.duplicate_option", path: "--json", message: "Duplicate option.", status: 2)
        }
        let positional = tokens.filter { $0 != "--json" }
        guard !positional.contains(where: { $0.hasPrefix("-") }), positional.count == (command == "review" ? 1 : 0) else {
            throw CLIError(code: "cli.invalid_arguments", path: "app." + command, message: usage, status: 2)
        }
        let context = try BundledCLI.current()
        var packageURL: URL?
        if let path = positional.first {
            let url = BundledCLI.canonical(URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
            guard url.pathExtension.lowercased() == "json" else {
                throw CLIError(code: "app.invalid_package", path: path, message: "Review requires a packed JSON package.")
            }
            let package = try ExtensionPackageLoader.load(from: url)
            let issues = ExtensionPackageValidator.validate(package) + AuthoringCompatibility.diagnostics(package, hostVersion: context.version)
            guard issues.isEmpty else { throw ExtensionPackageError(diagnostics: issues) }
            packageURL = url
        }
        // Another copy could be an older build without this handoff contract. Never replace it.
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: BundledCLI.bundleIdentifier) where !app.isTerminated {
            guard let url = app.bundleURL, BundledCLI.canonical(url) == context.app else {
                throw CLIError(code: "app.other_copy_running", path: context.app.path,
                               message: "Quit the other Spira copy, then retry from the App you want to use.")
            }
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        var request = URLComponents()
        request.scheme = "spira-author"; request.host = command
        if let packageURL { request.queryItems = [.init(name: "path", value: packageURL.path)] }
        guard let url = request.url else { throw CLIError(code: "app.invalid_request", path: command, message: "Cannot encode App request.") }
        process.arguments = ["-a", context.app.path, url.absoluteString]
        let errors = Pipe(); process.standardError = errors; process.standardOutput = FileHandle.nullDevice
        try process.run()
        let errorData = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw CLIError(code: "app.open_failed", path: context.app.path,
                           message: String(data: errorData, encoding: .utf8) ?? "Launch Services rejected the request.")
        }
        var output = AuthorCLI.result(command: "app." + command)
        output["status"] = "requested"
        output["appPath"] = context.app.path
        output["reviewConfirmed"] = false
        output["saved"] = false
        output["applied"] = false
        if let packageURL { output["packagePath"] = packageURL.path }
        if tokens.contains("--json") { CLIOutput.write(output) }
        else { print("Requested Spira \(command). Review, saving and use require confirmation in the App.") }
    }
}
#endif
