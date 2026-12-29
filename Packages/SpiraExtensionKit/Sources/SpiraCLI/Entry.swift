import Foundation
import SpiraExtensionKit

@main
enum SpiraEntry {
    static func main() {
        exit(SpiraCommandRouter.run(Array(CommandLine.arguments.dropFirst())))
    }
}

/// Root routing is separate from extension parsing so future IPC commands can
/// provide their own parser and transport without changing repository commands.
enum SpiraCommandRouter {
    static func run(_ arguments: [String]) -> Int32 {
        let json = arguments.contains("--json")
        do {
#if SPIRA_APP_CLI || !SPIRA_AUTHOR_SDK
            if NativeGestureCommands.handles(arguments) { return NativeGestureCommands.run(arguments) }
            if ControlCommands.handles(arguments) { return ControlCommands.run(arguments) }
#endif
#if SPIRA_APP_CLI
            if arguments.first == "app" { try AppHandoff.run(Array(arguments.dropFirst())); return 0 }
            if arguments.first == "cli" { try CLIInstallation.run(Array(arguments.dropFirst())); return 0 }
#endif
            if let command = arguments.first, ["version", "--version", "capabilities"].contains(command) {
                try AuthorCLI.run(command: command, arguments: Array(arguments.dropFirst()))
                return 0
            }
#if !SPIRA_AUTHOR_SDK
            if arguments.first == "raycast" { return try RaycastCommands.run(Array(arguments.dropFirst())) }
#endif
            if arguments == ["--help"] || arguments == ["help"] || arguments.isEmpty {
#if SPIRA_AUTHOR_SDK
                #if SPIRA_APP_CLI
                print(AuthorCLI.usage + "\n\n" + CLIInstallation.usage + "\n\n" + AppHandoff.usage + "\n\n" + ControlCommands.usage + "\n\n" + NativeGestureCommands.usage + "\n\n" + ExtensionCommand.usage)
#else
                print(AuthorCLI.usage + "\n\n" + ExtensionCommand.usage)
#endif
#else
                print(AuthorCLI.usage + "\n\n" + ExtensionCommand.usage + "\n\n" + ControlCommands.usage + "\n\n" + NativeGestureCommands.usage + "\n\n" + RaycastCommands.usage)
#endif
                return 0
            }
            guard arguments.first == "extension" else {
#if SPIRA_AUTHOR_SDK
                let message = "Expected 'extension', 'version' or 'capabilities'. Use --help for author commands."
#else
                let message = "Expected 'extension', 'version', 'capabilities', 'config', 'gesture' or 'raycast'. Use --help for usage."
#endif
                throw CLIError(code: "cli.unknown_command", path: "command", message: message, status: 2)
            }
            try ExtensionCommand.run(Array(arguments.dropFirst()))
            return 0
        } catch {
            let failure = CLIError.convert(error)
            var result: [String: Any] = ["ok": false, "diagnostics": failure.diagnostics]
#if SPIRA_AUTHOR_SDK
            result["cliProtocolVersion"] = AuthorCLI.protocolVersion
#else
            if !["config", "gesture", "raycast"].contains(arguments.first ?? "") {
                result["cliProtocolVersion"] = AuthorCLI.protocolVersion
            }
#endif
            if json {
                CLIOutput.write(result)
            } else {
                for diagnostic in failure.diagnostics {
                    let line = "\(diagnostic["code"]!): \(diagnostic["path"]!): \(diagnostic["message"]!)\n"
                    FileHandle.standardError.write(Data(line.utf8))
                }
            }
            return failure.status
        }
    }
}

struct CLIError: Error {
    let diagnostics: [[String: String]]
    let status: Int32

    init(code: String, path: String, message: String, status: Int32 = 1) {
        diagnostics = [["code": code, "path": path, "message": message]]
        self.status = status
    }

    init(diagnostics: [ExtensionDiagnostic]) {
        self.diagnostics = diagnostics.map { ["code": $0.code, "path": $0.path, "message": $0.message] }
        status = 1
    }

    static func convert(_ error: Error) -> CLIError {
        if let failure = error as? CLIError { return failure }
        if let failure = error as? ExtensionPackageError { return CLIError(diagnostics: failure.diagnostics) }
        if let diagnostic = error as? ExtensionDiagnostic { return CLIError(diagnostics: [diagnostic]) }
        if let decoding = error as? DecodingError {
            let context: DecodingError.Context
            switch decoding {
            case .typeMismatch(_, let value), .valueNotFound(_, let value), .keyNotFound(_, let value), .dataCorrupted(let value): context = value
            @unknown default: return CLIError(code: "cli.decode_failed", path: "package", message: "Invalid package JSON.")
            }
            return CLIError(code: "cli.decode_failed", path: context.codingPath.map(\.stringValue).joined(separator: "."), message: context.debugDescription)
        }
        return CLIError(code: "cli.operation_failed", path: "package", message: String(describing: error))
    }
}

enum CLIOutput {
    static func write(_ object: Any) {
        do {
            let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data("\n".utf8))
        } catch {
            FileHandle.standardError.write(Data("cli.output_failed: Cannot encode JSON output.\n".utf8))
        }
    }

    static func object<T: Encodable>(_ value: T) throws -> Any {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(value))
    }
}
