import Foundation
import SpiraExtensionKit

typealias ActionType = ActionKind
typealias ShortcutModifier = ExtensionShortcutModifier
typealias ShortcutSpec = ExtensionKeyboardShortcut

/// The type tag and payload are encoded explicitly to keep exported JSON stable.
enum ActionConfiguration: Equatable, Codable {
    case keyboardShortcut(ShortcutSpec)
    case launchApplication(bundleIdentifier: String)
    case openURL(String)
    case localCommand(executable: String, arguments: [String], requiredFiles: [String] = [])
    case shellCommand(command: String, workingDirectory: String?)
    case appleScript(String)
    case macOSShortcut(String)
    case raycastCommand(String)
    case windowCommand(ExtensionWindowCommand)
    case windowLayout(ExtensionWindowLayout)
    case volume
    case brightness
    case needsLocalSetup(ActionType)

    var type: ActionType {
        switch self {
        case .keyboardShortcut: .keyboardShortcut
        case .launchApplication: .launchApplication
        case .openURL: .openURL
        case .localCommand: .localCommand
        case .shellCommand: .shellCommand
        case .appleScript: .appleScript
        case .macOSShortcut: .macOSShortcut
        case .raycastCommand: .raycastCommand
        case .windowLayout: .windowLayout
        case .windowCommand: .windowCommand
        case .volume: .volume
        case .brightness: .brightness
        case .needsLocalSetup(let type): type
        }
    }

    private enum CodingKeys: String, CodingKey {
        case type, shortcut, bundleIdentifier, url, command, workingDirectory, executable, arguments, requiredFiles
        case layout, script, shortcutName, deeplink, needsLocalSetup
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(ActionType.self, forKey: .type)
        if (c.contains(.needsLocalSetup) ? try c.decode(Bool.self, forKey: .needsLocalSetup) : nil) == true {
            try checkNativeFields(decoder, ["type", "needsLocalSetup"])
            self = .needsLocalSetup(type)
            return
        }
        switch type {
        case .keyboardShortcut:
            try checkNativeFields(decoder, ["type", "shortcut"])
            self = .keyboardShortcut(try c.decode(ShortcutSpec.self, forKey: .shortcut))
        case .launchApplication:
            try checkNativeFields(decoder, ["type", "bundleIdentifier"])
            self = .launchApplication(bundleIdentifier: try c.decode(String.self, forKey: .bundleIdentifier))
        case .openURL:
            try checkNativeFields(decoder, ["type", "url"])
            self = .openURL(try c.decode(String.self, forKey: .url))
        case .localCommand:
            try checkNativeFields(decoder, ["type", "executable", "arguments", "requiredFiles"])
            self = .localCommand(executable: try c.decode(String.self, forKey: .executable), arguments: try c.decode([String].self, forKey: .arguments), requiredFiles: c.contains(.requiredFiles) ? try c.decode([String].self, forKey: .requiredFiles) : [])
        case .shellCommand:
            try checkNativeFields(decoder, ["type", "command", "workingDirectory"])
            self = .shellCommand(command: try c.decode(String.self, forKey: .command),
                                               workingDirectory: (c.contains(.workingDirectory) ? try c.decode(String.self, forKey: .workingDirectory) : nil))
        case .appleScript:
            try checkNativeFields(decoder, ["type", "script"])
            self = .appleScript(try c.decode(String.self, forKey: .script))
        case .macOSShortcut:
            try checkNativeFields(decoder, ["type", "shortcutName"])
            self = .macOSShortcut(try c.decode(String.self, forKey: .shortcutName))
        case .raycastCommand:
            try checkNativeFields(decoder, ["type", "deeplink"])
            self = .raycastCommand(try c.decode(String.self, forKey: .deeplink))
        case .windowLayout:
            try checkNativeFields(decoder, ["type", "layout"])
            self = .windowLayout(try c.decode(ExtensionWindowLayout.self, forKey: .layout))
        case .windowCommand:
            try checkNativeFields(decoder, ["type", "command"])
            self = .windowCommand(try c.decode(ExtensionWindowCommand.self, forKey: .command))
        case .volume:
            try checkNativeFields(decoder, ["type"])
            self = .volume
        case .brightness:
            try checkNativeFields(decoder, ["type"])
            self = .brightness
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(type, forKey: .type)
        switch self {
        case .keyboardShortcut(let shortcut): try c.encode(shortcut, forKey: .shortcut)
        case .launchApplication(let bundleID): try c.encode(bundleID, forKey: .bundleIdentifier)
        case .openURL(let url): try c.encode(url, forKey: .url)
        case .localCommand(let executable, let arguments, let requiredFiles): try c.encode(executable, forKey: .executable); try c.encode(arguments, forKey: .arguments); if !requiredFiles.isEmpty { try c.encode(requiredFiles, forKey: .requiredFiles) }
        case .shellCommand(let command, let directory):
            try c.encode(command, forKey: .command)
            try c.encodeIfPresent(directory, forKey: .workingDirectory)
        case .appleScript(let script): try c.encode(script, forKey: .script)
        case .macOSShortcut(let name): try c.encode(name, forKey: .shortcutName)
        case .raycastCommand(let link): try c.encode(link, forKey: .deeplink)
        case .windowLayout(let layout): try c.encode(layout, forKey: .layout)
        case .windowCommand(let command): try c.encode(command, forKey: .command)
        case .volume, .brightness: break
        case .needsLocalSetup: try c.encode(true, forKey: .needsLocalSetup)
        }
    }
}

struct SpiraAction: Codable, Equatable, Identifiable {
    var id: String
    var name: String {
        didSet { if name != oldValue { builtInName = nil; title = nil } }
    }
    var title: [String: String]? = nil
    var builtInName: BuiltInName? = nil
    var appearance: ContentAppearanceState
    var icon: ExtensionIcon {
        get { appearance.icon ?? .systemSymbol(type.defaultIconSymbol) }
        set { appearance.icon = newValue }
    }
    var configuration: ActionConfiguration
    var isEnabled: Bool = true
    var scope: ExecutionScope = .universal
    var origin: ContentOrigin? = nil
    var templateSlot: GestureActionSlot? = nil
    var type: ActionType { configuration.type }

    init(id: String = UUID().uuidString, name: String, icon: ExtensionIcon,
         configuration: ActionConfiguration, isEnabled: Bool = true, builtInName: BuiltInName? = nil,
         templateSlot: GestureActionSlot? = nil) {
        self.id = id; self.name = name; self.appearance = .init(icon: icon)
        self.configuration = configuration; self.isEnabled = isEnabled; self.builtInName = builtInName
        self.templateSlot = templateSlot
    }
    init(id: String = UUID().uuidString, name: String, icon: String,
         configuration: ActionConfiguration, isEnabled: Bool = true, builtInName: BuiltInName? = nil,
         templateSlot: GestureActionSlot? = nil) {
        self.init(id: id, name: name, icon: .systemSymbol(icon), configuration: configuration,
            isEnabled: isEnabled, builtInName: builtInName, templateSlot: templateSlot)
    }
    init(id: String = UUID().uuidString, name: String, appearance: ContentAppearanceState = .init(),
         configuration: ActionConfiguration, isEnabled: Bool = true, builtInName: BuiltInName? = nil,
         templateSlot: GestureActionSlot? = nil) {
        self.id = id; self.name = name; self.appearance = appearance; self.configuration = configuration
        self.isEnabled = isEnabled; self.builtInName = builtInName; self.templateSlot = templateSlot
    }
    mutating func setUserName(_ value: String) {
        name = value
        title = nil
        builtInName = nil
    }
    private enum CodingKeys: String, CodingKey { case id, name, title, appearance, configuration, isEnabled, builtInName, templateSlot, scope, origin }
    init(from decoder: Decoder) throws {
        try checkNativeFields(decoder, ["id", "name", "title", "appearance", "configuration", "isEnabled", "builtInName", "templateSlot", "scope", "origin"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        scope = try c.decode(ExecutionScope.self, forKey: .scope)
        origin = c.contains(.origin) ? try c.decode(ContentOrigin.self, forKey: .origin) : nil
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        title = c.contains(.title) ? try c.decode([String: String].self, forKey: .title) : nil
        appearance = try c.decode(ContentAppearanceState.self, forKey: .appearance)
        configuration = try c.decode(ActionConfiguration.self, forKey: .configuration)
        isEnabled = try c.decode(Bool.self, forKey: .isEnabled)
        builtInName = (c.contains(.builtInName) ? try c.decode(BuiltInName.self, forKey: .builtInName) : nil)
        templateSlot = (c.contains(.templateSlot) ? try c.decode(GestureActionSlot.self, forKey: .templateSlot) : nil)
    }

}


enum ActionCapability { case oneShot, continuous }
enum ActionPresentation { case badge, value }

extension SpiraAction {
    var descriptor: ActionDescriptor { ActionRegistry.descriptor(type) }
    var capability: ActionCapability {
        descriptor.capability == .scalar ? .continuous : .oneShot
    }
    var presentation: ActionPresentation {
        switch type {
        case .volume, .brightness: .value
        default: .badge
        }
    }
}


extension SpiraAction {
    /// Incomplete editor values are persisted, but never offered for execution.
    var isConfigured: Bool {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if case .needsLocalSetup = configuration { return false }
        if let portable = configuration.portableDefinition { return portable.diagnostics().isEmpty }
        switch configuration {
        case .shellCommand(let value, _), .appleScript(let value): return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        default: return false
        }
    }
}


extension ActionConfiguration {
    /// Portable subset; local scripts never acquire a package representation.
    var portableDefinition: ExtensionActionConfiguration? {
        switch self {
        case .keyboardShortcut(let value): .keyboardShortcut(value)
        case .launchApplication(let value): .launchApplication(bundleIdentifier: value)
        case .openURL(let value): .openURL(value)
        case .localCommand(let executable, let arguments, let requiredFiles): .localCommand(executable: executable, arguments: arguments, requiredFiles: requiredFiles)
        case .macOSShortcut(let value): .macOSShortcut(shortcutName: value)
        case .raycastCommand(let value): .raycastCommand(deeplink: value)
        case .windowLayout(let value): .windowLayout(value)
        case .windowCommand(let value): .windowCommand(value)
        case .volume: .volume
        case .brightness: .brightness
        case .needsLocalSetup(let value): .needsLocalSetup(value.rawValue)
        case .shellCommand, .appleScript: nil
        }
    }
}

extension ActionConfiguration {
    var nativeWindowRequest: NativeWindowRequest? {
        switch self {
        case .windowCommand(let command): .command(command)
        case .windowLayout(let layout): .layout(layout)
        default: nil
        }
    }
}

/// Descriptive provenance. Missing sources never invalidate a local snapshot.
struct ContentOrigin: Codable, Equatable {
    enum Kind: String, Codable { case operation, gesture }
    let packageID: String
    let packageVersion: String
    let contentKind: Kind
    let contentID: String
    private enum CodingKeys: String, CodingKey { case packageID, packageVersion, contentKind, contentID }
    init(packageID: String, packageVersion: String, contentKind: Kind, contentID: String) {
        self.packageID = packageID; self.packageVersion = packageVersion; self.contentKind = contentKind; self.contentID = contentID
    }
    init(from decoder: Decoder) throws {
        try checkNativeFields(decoder, ["packageID", "packageVersion", "contentKind", "contentID"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        packageID = try c.decode(String.self, forKey: .packageID); packageVersion = try c.decode(String.self, forKey: .packageVersion)
        contentKind = try c.decode(Kind.self, forKey: .contentKind); contentID = try c.decode(String.self, forKey: .contentID)
        try validate()
    }
    func validate() throws {
        guard !packageID.isEmpty, SemanticVersion(packageVersion) != nil, !contentID.isEmpty else { throw ExtensionDiagnostic(code: "invalid_origin", path: "origin", message: "Invalid content provenance.") }
    }
}
