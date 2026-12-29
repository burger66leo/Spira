import SpiraExtensionIO
import Foundation
import SpiraExtensionKit

/// One description drives parsing, public help and configuration discovery.
struct ExtensionCommandSpecification {
    let name: String
    let operand: String?
    let options: [String]
    let scope: String
    let summary: String

    static let all: [Self] = [
        .init(name: "init", operand: "PATH", options: ["--starter", "--name", "--id", "--author", "--license", "--universal", "--app-bundle-id", "--with-configuration", "--non-interactive"], scope: "authorFiles", summary: "Create operations, an independent gesture and an optional arrangement"),
        .init(name: "set-icon", operand: "PATH", options: ["--target", "--file", "--symbol"], scope: "authorFiles", summary: "Set one package/operation/gesture SVG or symbol icon without changing its release"),
        .init(name: "validate", operand: "PATH", options: [], scope: "readOnly", summary: "Validate package format, references and supported capabilities"),
        .init(name: "check-local", operand: "PATH", options: [], scope: "localDependencies", summary: "Check declared executables and files without running commands"),
        .init(name: "pack", operand: "PATH", options: ["--output"], scope: "authorFiles", summary: "Validate and write portable package JSON"),
        .init(name: "schema", operand: nil, options: ["--schema-dir"], scope: "readOnly", summary: "Print available JSON schemas"),
    ]
    static let optionArguments = ["--name": "NAME", "--id": "ID", "--author": "AUTHOR", "--license": "LICENSE", "--app-bundle-id": "BUNDLE_ID", "--starter": "NAME", "--output": "FILE", "--schema-dir": "PATH", "--target": "TARGET", "--file": "SVG", "--symbol": "NAME"]
    static let commonOptions = ["--json"]
    static let requiredOptions: [String: [String]] = ["pack": ["--output"], "set-icon": ["--target"]]

    var discovery: [String: Any] {
        var value: [String: Any] = ["name": "extension." + name, "arguments": operand.map { [$0] } ?? [],
         "options": Self.commonOptions + options, "requiredOptions": Self.requiredOptions[name] ?? [],
         "scope": scope,
         "optionArguments": Dictionary(uniqueKeysWithValues: (Self.commonOptions + options).compactMap { option in
             Self.optionArguments[option].map { (option, $0) }
         })]
        if name == "init" {
            value["noninteractiveRequiredOptions"] = ["--name", "--id", "--author", "--license"]
            value["scopeOptions"] = ["--universal", "--app-bundle-id"]
        }
        return value
    }
}

struct ExtensionOptions {
    let command: String
    var operands: [String] = []
    var starterName: String?
    var initValues: [String: String] = [:]
    var applicationBundleIDs: [String] = []
    var universal = false
    var withConfiguration = false
    var nonInteractive = false
    var json = false
    var output: URL?
    var schemaDirectory: URL?
    var iconOptions: [String: String] = [:]

    init(_ arguments: [String]) throws {
        // Global options may appear before or after the subcommand.
        var command: String?
        var seen = Set<String>()
        var index = 0
        while index < arguments.count {
            let token = arguments[index]
            if token.hasPrefix("-") {
                guard Set(ExtensionCommandSpecification.commonOptions + ExtensionCommandSpecification.all.flatMap(\.options)).contains(token) else {
                    throw CLIError(code: "cli.unknown_option", path: token, message: "Unknown option '\(token)'.", status: 2)
                }
                guard seen.insert(token).inserted || token == "--app-bundle-id" else {
                    throw CLIError(code: "cli.duplicate_option", path: token, message: "Option '\(token)' was supplied more than once.", status: 2)
                }
                switch token {
                case "--json": json = true
                case "--universal": universal = true
                case "--with-configuration": withConfiguration = true
                case "--non-interactive": nonInteractive = true
                default:
                    index += 1
                    guard index < arguments.count, !arguments[index].hasPrefix("-"), !arguments[index].isEmpty else {
                        throw CLIError(code: "cli.missing_value", path: token, message: "Option '\(token)' requires a value.", status: 2)
                    }
                    if ["--target", "--file", "--symbol"].contains(token) { iconOptions[token] = arguments[index]; index += 1; continue }
                    if token == "--app-bundle-id" {
                        let value = arguments[index]
                        guard !applicationBundleIDs.contains(value) else { throw CLIError(code: "cli.duplicate_option", path: token, message: "App bundle IDs must be unique.", status: 2) }
                        applicationBundleIDs.append(value); index += 1; continue
                    }
                    if ["--name", "--id", "--author", "--license", "--app-bundle-id"].contains(token) {
                        initValues[String(token.dropFirst(2))] = arguments[index]; index += 1; continue
                    }
                    if token == "--starter" { starterName = arguments[index]; index += 1; continue }
                    let url = URL(fileURLWithPath: (arguments[index] as NSString).expandingTildeInPath)
                    if token == "--output" { output = url }
                    if token == "--schema-dir" { schemaDirectory = url }
                }
            } else if command == nil {
                command = token
            } else {
                operands.append(token)
            }
            index += 1
        }
        guard let command, let specification = ExtensionCommandSpecification.all.first(where: { $0.name == command }) else {
            throw CLIError(code: "cli.unknown_command", path: "extension.command", message: "Expected an extension subcommand. Use --help for usage.", status: 2)
        }
        self.command = command
        let count = specification.operand == nil ? 0 : 1
        guard operands.count == count else {
            throw CLIError(code: "cli.invalid_arguments", path: "extension.\(command)", message: "Command '\(command)' requires \(count) positional argument(s).", status: 2)
        }
        for option in seen.sorted() where !ExtensionCommandSpecification.commonOptions.contains(option) && !specification.options.contains(option) {
            throw Self.unsupported(option, command)
        }
        if let starterName {
            guard ExtensionScaffold.starterNames.contains(starterName) else {
                throw CLIError(code: "cli.invalid_starter", path: "--starter", message: "Choose one of: " + ExtensionScaffold.starterNames.joined(separator: ", ") + ".", status: 2)
            }
        }
        for option in ExtensionCommandSpecification.requiredOptions[command] ?? [] where !seen.contains(option) {
            throw CLIError(code: "cli.missing_option", path: option, message: "Command '\(command)' requires \(option) FILE.", status: 2)
        }
    }

    private static func unsupported(_ option: String, _ command: String) -> CLIError {
        CLIError(code: "cli.unsupported_option", path: option, message: "Option '\(option)' is not supported by '\(command)'.", status: 2)
    }
}

enum ExtensionCommand {
    static let usage = "Usage: spira extension COMMAND [--json]\n" +
        ExtensionCommandSpecification.all.map { specification in
            let arguments = specification.operand.map { " " + $0 } ?? ""
            return "  \(specification.name)\(arguments)\t\(specification.summary)"
        }.joined(separator: "\n") + """

    Starters: window-halves, window-dial, volume, resolve-shuttle, calendar-days, raycast-command.
    Init asks for name, ID, author, license and universal/exact-App scope in a terminal.
    Scripts supply --name NAME --id ID --author AUTHOR --license LICENSE and --universal or --app-bundle-id ID.
    Use --with-configuration for suggested placements; --non-interactive suppresses all prompts.
    Use --starter NAME with init; --output FILE is required for pack.
    Exit codes: 0 success; 1 package/I/O failure; 2 invalid usage.
    """

    static func run(_ arguments: [String]) throws {
        if arguments == ["--help"] || arguments == ["help"] { print(usage); return }
        let options = try ExtensionOptions(arguments)
        var result = AuthorCLI.result(command: "extension.\(options.command)")
        var message = ""
        switch options.command {
        case "init":
            let destination = fileURL(options.operands[0])
            guard !FileManager.default.fileExists(atPath: destination.path) else {
                throw CLIError(code: "cli.destination_exists", path: "path", message: "Init destination already exists: " + destination.path)
            }
            let input = try ExtensionInitInput.resolve(options)
            let files = try ExtensionScaffold.write(to: destination, input: input)
            result["path"] = destination.path
            result["files"] = files
            let roles = Dictionary(uniqueKeysWithValues: files.map { file in
                (file, file == "manifest.json" ? "Package metadata, App restrictions, operations and optional gesture arrangement." : "Independent typed gesture, display metadata and operation references.")
            })
            result["fileRoles"] = roles
            message = "Created package at \(destination.path).\n" + files.map { $0 + " — " + roles[$0]! }.joined(separator: "\n") + "\nNext: spira extension validate \(destination.path)"
        case "set-icon":
            let path = fileURL(options.operands[0])
            let target = options.iconOptions["--target"]!
            guard (options.iconOptions["--file"] != nil) != (options.iconOptions["--symbol"] != nil) else {
                throw CLIError(code: "cli.invalid_arguments", path: "icon", message: "Supply exactly one of --file FILE.svg or --symbol NAME.", status: 2)
            }
            let icon: ExtensionIcon
            if let file = options.iconOptions["--file"] { icon = .svg(try ExtensionSVGIcon.load(from: fileURL(file))) }
            else { icon = .systemSymbol(options.iconOptions["--symbol"]!) }
            var package = try validated(path)
            guard try path.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
                throw CLIError(code: "cli.invalid_arguments", path: "path", message: "Set-icon requires a workspace directory.", status: 2)
            }
            let originalPackage = package
            let file: URL
            var gestureToWrite: ExtensionGesture?
            if target == "package" {
                package.manifest.icon = icon
                file = path.appendingPathComponent("manifest.json")
            } else if target.hasPrefix("operation:"), let index = package.manifest.operations.firstIndex(where: { $0.id == String(target.dropFirst(10)) }) {
                package.manifest.operations[index].icon = icon
                file = path.appendingPathComponent("manifest.json")
            } else if target.hasPrefix("gesture:"), let index = package.gestures.firstIndex(where: { $0.id == String(target.dropFirst(8)) }) {
                package.gestures[index].icon = icon
                file = path.appendingPathComponent(package.manifest.gestures[index]); gestureToWrite = package.gestures[index]
            } else { throw CLIError(code: "cli.invalid_arguments", path: "--target", message: "Choose package, operation:ID or gesture:ID.", status: 2) }
            let issues = ExtensionPackageValidator.validate(package)
            guard issues.isEmpty else { throw CLIError(diagnostics: issues) }
            let previous = try Data(contentsOf: file)
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let bytes = try gestureToWrite.map { try encoder.encode($0) } ?? encoder.encode(package.manifest)
            guard try validated(path) == originalPackage, try Data(contentsOf: file) == previous else { throw CLIError(code: "cli.source_changed", path: file.path, message: "Workspace changed; run set-icon again.") }
            try bytes.write(to: file, options: .atomic)
            result["path"] = file.path; message = "Updated icon in " + file.path + ". Choose the next package release explicitly."
        case "validate":
            let package = try validated(fileURL(options.operands[0]))
            result["package"] = try CLIOutput.object(package)
            result["diagnostics"] = [] as [String]
            message = "Valid extension: \(package.manifest.id) (\(package.manifest.version))."
        case "check-local":
            let package = try validated(fileURL(options.operands[0]))
            let configurations = try package.content().operations.map(\.configuration)
            let dependencies = LocalCommandDependencies.inspect(configurations)
            result["dependencies"] = try CLIOutput.object(dependencies)
            let missing = dependencies.filter { !$0.isAvailable }
            result["ok"] = missing.isEmpty
            result["diagnostics"] = missing.map { ["code": "local_dependency_unavailable", "path": $0.path, "message": $0.kind == .executable ? "Executable is missing or not executable." : "Required file is missing or not readable."] }
            message = dependencies.map { "\($0.isAvailable ? "Available" : "Missing")\t\($0.kind.rawValue)\t\($0.path)" }.joined(separator: "\n")
            if !missing.isEmpty {
                throw CLIError(diagnostics: missing.map { .init(code: "local_dependency_unavailable", path: $0.path, message: $0.kind == .executable ? "Executable is missing or not executable." : "Required file is missing or not readable.") })
            }
            if options.json { CLIOutput.write(result) } else { print(message.isEmpty ? "No declared local dependencies." : message) }
            return
        case "pack":
            let input = fileURL(options.operands[0])
            let package = try validated(input)
            try rejectSourceOutput(options.output!, input: input, package: package)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try encoder.encode(package).write(to: options.output!, options: .atomic)
            result["path"] = options.output!.path
            result["id"] = package.manifest.id
            message = "Exported \(package.manifest.id) to \(options.output!.path)."
        case "schema":
            result["schemas"] = try ExtensionSchemas.load(explicitDirectory: options.schemaDirectory)
            // Schema output is machine-readable even without --json.
            CLIOutput.write(options.json ? result : result["schemas"]!)
            return
        default: preconditionFailure("Parser accepted an unhandled command")
        }
        if options.json { CLIOutput.write(result) } else { print(message) }
    }

    private static func fileURL(_ path: String) -> URL {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
    }

    private static func validated(_ url: URL) throws -> ExtensionPackage {
        let package = try ExtensionPackageLoader.load(from: url)
        let diagnostics = ExtensionPackageValidator.validate(package)
        guard diagnostics.isEmpty else { throw CLIError(diagnostics: diagnostics) }
        return package
    }

    private static func rejectSourceOutput(_ output: URL, input: URL, package: ExtensionPackage) throws {
        let isDirectory = try input.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
        let sources = isDirectory
            ? (["manifest.json"] + package.manifest.gestures).map { input.appendingPathComponent($0) }
            : [input]
        func identity(_ url: URL) -> NSObject? {
            (try? url.resourceValues(forKeys: [.fileResourceIdentifierKey]))?.fileResourceIdentifier as? NSObject
        }
        let destination = output.standardizedFileURL.resolvingSymlinksInPath()
        let destinationIdentity = identity(destination)
        for source in sources {
            let canonical = source.standardizedFileURL.resolvingSymlinksInPath()
            // File identity also covers case aliases and hard links on the current filesystem.
            if destination == canonical || destinationIdentity.map({ $0.isEqual(identity(canonical)) }) == true {
                throw CLIError(code: "cli.output_overlaps_source", path: "--output",
                               message: "Choose an output file separate from the input JSON, source manifest and listed gesture files.", status: 2)
            }
        }
    }


}

enum ExtensionCapabilities {
    static var values: [[String: Any]] { ActionRegistry.packageDescriptors.map(\.discoveryObject) }
}
