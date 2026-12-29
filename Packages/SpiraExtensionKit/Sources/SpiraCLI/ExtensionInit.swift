import Foundation
import Darwin
import SpiraExtensionKit

struct ExtensionInitInput {
    let name: String
    let id: String
    let author: String
    let license: String
    let scope: ExecutionScope
    let starter: String
    let withConfiguration: Bool

    static func resolve(_ options: ExtensionOptions) throws -> Self {
        let interactive = !options.nonInteractive && isatty(STDIN_FILENO) != 0 && isatty(STDERR_FILENO) != 0
        func field(_ key: String, _ label: String, defaultValue: String? = nil,
                   valid: (String) -> Bool = { !$0.isEmpty }) throws -> String {
            if let supplied = options.initValues[key] {
                guard valid(supplied) else { throw invalid(key, "Invalid " + label + ".") }
                return supplied
            }
            guard interactive else {
                if let defaultValue { return defaultValue }
                throw invalid(key, "Supply --" + key + " when terminal input is unavailable.")
            }
            while true {
                let suffix = defaultValue.map { " [" + $0 + "]" } ?? ""
                FileHandle.standardError.write(Data((label + suffix + ": ").utf8))
                guard let line = readLine() else { throw invalid(key, "Input ended; no package was created.") }
                let answer = line.trimmingCharacters(in: .whitespacesAndNewlines)
                let value = answer.isEmpty ? defaultValue ?? "" : answer
                if valid(value) { return value }
                FileHandle.standardError.write(Data(("Invalid " + label + ". Try again.\n").utf8))
            }
        }
        let starterInput = try Self.starter(options: options, interactive: interactive)
        if options.withConfiguration && starterInput == "raycast-command" {
            throw invalid("with-configuration", "Configure the Raycast command before adding a Dial configuration.")
        }
        let suppliedScope = options.applicationBundleIDs.isEmpty ? nil : options.applicationBundleIDs
        guard !(options.universal && suppliedScope != nil) else { throw invalid("scope", "Choose --universal or --app-bundle-id.") }
        let resolveBundle = "com.blackmagic-design.DaVinciResolve"
        if starterInput == "resolve-shuttle",
           options.universal || suppliedScope.map({ $0 != [resolveBundle] }) == true {
            throw invalid("scope", "The Resolve starter requires --app-bundle-id " + resolveBundle + ".")
        }
        for (key, value) in options.initValues {
            guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw invalid(key, "Supply a nonempty value.") }
            if key == "id", !ExtensionPackageValidator.validPackageID(value) { throw invalid(key, "Supply a lowercase reverse-domain package ID.") }
        }
        let name = try field("name", "Package name")
        let id = try field("id", "Package ID", valid: ExtensionPackageValidator.validPackageID)
        let author = try field("author", "Author")
        let license = try field("license", "License")
        let scope: ExecutionScope
        if starterInput == "resolve-shuttle" { scope = .applications(bundleIdentifiers: [resolveBundle]) }
        else if options.universal { scope = .universal }
        else if let suppliedScope {
            guard suppliedScope.allSatisfy(validBundle) else { throw invalid("app-bundle-id", "Supply exact App bundle IDs.") }
            scope = .applications(bundleIdentifiers: suppliedScope)
        }
        else {
            let label = starterInput == "resolve-shuttle"
                ? "App bundle ID (Resolve requires " + resolveBundle + ")"
                : "Scope (universal or comma-separated exact App bundle IDs)"
            let value = try field("scope", label, valid: {
                starterInput == "resolve-shuttle" ? $0 == resolveBundle : $0 == "universal" || $0.split(separator: ",", omittingEmptySubsequences: false).allSatisfy { validBundle($0.trimmingCharacters(in: .whitespaces)) }
            })
            scope = value == "universal" ? .universal : .applications(bundleIdentifiers: value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
        }
        guard starterInput != "resolve-shuttle" || scope.bundleIdentifiers?.contains(resolveBundle) == true else {
            throw invalid("scope", "The Resolve starter requires its exact App bundle ID.")
        }
        var kit = options.withConfiguration
        if interactive && !kit && starterInput != "raycast-command" {
            kit = try field("with-configuration", "Include suggested configuration? (yes/no)", defaultValue: "no",
                            valid: { ["yes", "no"].contains($0) }) == "yes"
        }
        guard !kit || starterInput != "raycast-command" else {
            throw invalid("with-configuration", "Configure the Raycast command before adding a Dial configuration.")
        }
        return .init(name: name, id: id, author: author, license: license, scope: scope, starter: starterInput, withConfiguration: kit)
    }

    private static func starter(options: ExtensionOptions, interactive: Bool) throws -> String {
        if let value = options.starterName { return value }
        guard interactive else { return "window-halves" }
        FileHandle.standardError.write(Data((ExtensionScaffold.starterNames.map { "  " + $0 + " — " + ExtensionScaffold.starterDescriptions[$0]! }.joined(separator: "\n") + "\n").utf8))
        while true {
            FileHandle.standardError.write(Data(("Starter (" + ExtensionScaffold.starterNames.joined(separator: ", ") + ") [window-halves]: ").utf8))
            guard let line = readLine() else { throw invalid("starter", "Input ended; no package was created.") }
            let answer = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if answer.isEmpty { return "window-halves" }
            if ExtensionScaffold.starterNames.contains(answer) { return answer }
            FileHandle.standardError.write(Data("Choose a listed starter.\n".utf8))
        }
    }
    private static func validBundle(_ value: String) -> Bool {
        value.range(of: ActionRegistry.bundleIdentifierPattern, options: .regularExpression) == value.startIndex..<value.endIndex
    }
    private static func invalid(_ path: String, _ message: String) -> CLIError {
        CLIError(code: "cli.invalid_init", path: path, message: message, status: 2)
    }
}
