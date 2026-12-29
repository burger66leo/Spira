import Foundation
import SpiraExtensionKit

/// CLI authoring utilities inspect/build links; they never dispatch a command.
enum RaycastCommands {
    static let usage = """
    spira raycast inspect DEEPLINK [--json]
    spira raycast build DEEPLINK [--launch-type MODE] [--arguments JSON] [--context JSON] [--fallback-text TEXT] [--json]
    Build preserves unspecified options and unknown query items. Empty arguments/context removes that option.
    """
    static func run(_ arguments: [String]) throws -> Int32 {
        if arguments.isEmpty || arguments == ["--help"] { print(usage); return 0 }
        guard ["inspect", "build"].contains(arguments[0]), arguments.count >= 2,
              !arguments[1].hasPrefix("--") else {
            throw CLIError(code: "raycast.invalid_arguments", path: "arguments", message: "Use raycast inspect/build DEEPLINK.", status: 2)
        }
        let link = try RaycastDeeplink(arguments[1])
        var options = try link.launchOptions
        var json = false, seen = Set<String>(), index = 2
        while index < arguments.count {
            let flag = arguments[index]
            guard seen.insert(flag).inserted else {
                throw CLIError(code: "raycast.duplicate_option", path: flag, message: "Options cannot repeat.", status: 2)
            }
            if flag == "--json" { json = true; index += 1; continue }
            guard arguments[0] == "build", ["--launch-type", "--arguments", "--context", "--fallback-text"].contains(flag),
                  index + 1 < arguments.count, !arguments[index + 1].hasPrefix("--") else {
                throw CLIError(code: "raycast.invalid_option", path: flag, message: "Unknown option or missing value.", status: 2)
            }
            let value = arguments[index + 1]
            switch flag {
            case "--launch-type": options.launchType = value.isEmpty ? nil : value
            case "--arguments": options.argumentsJSON = value.isEmpty ? nil : value
            case "--context": options.contextJSON = value.isEmpty ? nil : value
            default: options.fallbackText = value
            }
            index += 2
        }
        let result = try link.replacingOptions(options)
        if json {
            CLIOutput.write(["ok": true, "command": "raycast." + arguments[0], "deeplink": result,
                "owner": link.owner, "extensionName": link.extensionName, "commandName": link.commandName,
                "launchOptions": try CLIOutput.object(options), "completionObservable": false])
        } else if arguments[0] == "build" { print(result) }
        else { CLIOutput.write(["owner": link.owner, "extensionName": link.extensionName, "commandName": link.commandName, "launchOptions": try CLIOutput.object(options)]) }
        return 0
    }
}
