import Foundation

/// Stable capability vocabulary shared by native presentation and portable clients.
public enum ActionKind: String, Codable, CaseIterable {
    case keyboardShortcut, launchApplication, openURL, shellCommand, appleScript, localCommand
    case macOSShortcut, raycastCommand, windowCommand, windowLayout, volume, brightness
}
public enum ActionValueCapability: String, Codable { case command, scalar }
public enum ActionCompletionSemantics: String, Codable { case requestAccepted, effectObserved, valueSession }
public enum ActionSetupRequirement: String, Codable {
    case foregroundApplication, installedApplication, accessibilityWindow, none, localScript, namedShortcut, raycastCommand, audioDevice, supportedDisplay
}
public enum ActionOutcomeStatus: String, Codable { case success, requested, suppressed, unavailable, failed }
public struct ActionReceipt: Codable, Equatable {
    public let status: ActionOutcomeStatus
    public let diagnosticCode: String?
    public init(status: ActionOutcomeStatus, diagnosticCode: String? = nil) { self.status = status; self.diagnosticCode = diagnosticCode }
}
/// Native host commands: fixed axis and layout, no cycling or implicit provider fallback.
public enum ExtensionWindowCommand: String, Codable, CaseIterable, Sendable {
    case leftThird = "left-third", leftHalf = "left-half", leftTwoThirds = "left-two-thirds"
    case rightThird = "right-third", rightHalf = "right-half", rightTwoThirds = "right-two-thirds"
    case topHalf = "top-half", bottomHalf = "bottom-half"
    case topLeftQuarter = "top-left-quarter", topRightQuarter = "top-right-quarter"
    case bottomLeftQuarter = "bottom-left-quarter", bottomRightQuarter = "bottom-right-quarter"
    case centerThird = "center-third", centerHalf = "center-half", center
    case fillScreen = "maximize", restore
    case enterFullScreen = "enter-full-screen", exitFullScreen = "exit-full-screen"

    public var isFullScreenTransition: Bool { self == .enterFullScreen || self == .exitFullScreen }
}
/// Fractions of the inset desktop work area. Insets are macOS points, independent of scale.
public struct ExtensionWindowLayout: Codable, Equatable, Sendable {
    public enum Horizontal: String, Codable, CaseIterable, Sendable { case left, center, right }
    public enum Vertical: String, Codable, CaseIterable, Sendable { case top, center, bottom }
    public var width: Double
    public var height: Double
    public var horizontal: Horizontal
    public var vertical: Vertical
    public var margin: Double
    public init(width: Double = 0.65, height: Double = 1, horizontal: Horizontal = .left,
                vertical: Vertical = .center, margin: Double = 0) {
        self.width = width; self.height = height; self.horizontal = horizontal; self.vertical = vertical; self.margin = margin
    }
    public var isValid: Bool {
        width.isFinite && height.isFinite && margin.isFinite
            && (0.1...1).contains(width) && (0.1...1).contains(height) && (0...128).contains(margin)
    }
    private enum CodingKeys: String, CodingKey { case width, height, horizontal, vertical, margin }
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, ["width", "height", "horizontal", "vertical", "margin"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        width = try c.decode(Double.self, forKey: .width); height = try c.decode(Double.self, forKey: .height)
        horizontal = try c.decode(Horizontal.self, forKey: .horizontal); vertical = try c.decode(Vertical.self, forKey: .vertical)
        margin = try c.decode(Double.self, forKey: .margin)
        guard isValid else { throw ExtensionDiagnostic(code: "invalid_window_layout", path: wirePath(decoder.codingPath),
            message: "Width and height must be fractions from 0.1 through 1; margin must be 0 through 128 points.") }
    }
}
public enum ExtensionShortcutModifier: String, Codable, CaseIterable { case command, option, control, shift }
public struct ExtensionKeyboardShortcut: Codable, Equatable {
    public var keyCode: UInt16
    public var modifiers: [ExtensionShortcutModifier]
    public var display: String
    public init(keyCode: UInt16, modifiers: [ExtensionShortcutModifier], display: String) { self.keyCode = keyCode; self.modifiers = modifiers; self.display = display }
    private enum CodingKeys: String, CodingKey { case keyCode, modifiers, display }
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, ["keyCode", "modifiers", "display"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        keyCode = try c.decode(UInt16.self, forKey: .keyCode)
        modifiers = try c.decode([ExtensionShortcutModifier].self, forKey: .modifiers)
        display = try c.decode(String.self, forKey: .display)
    }
}
public struct ActionParameterDescriptor: Codable, Equatable {
    public enum Kind: String, Codable { case keyboardShortcut, bundleIdentifier, url, text, raycastDeeplink, windowCommand, windowLayout, executablePath, argumentList }
    public let field: String
    public let kind: Kind
    public let required: Bool
    public init(field: String, kind: Kind, required: Bool = true) { self.field = field; self.kind = kind; self.required = required }
}
public struct ActionDescriptor: Codable, Equatable {
    public let type: ActionKind
    public let capability: ActionValueCapability
    public let supportedRoutes: [GestureBehaviorContract.Route]
    public let minimumPackageVersion: Int?
    public let setupRequirement: ActionSetupRequirement
    public let completionSemantics: ActionCompletionSemantics
    public let parameters: [ActionParameterDescriptor]
    public let supportsLocalSetupSlot: Bool
    public var fields: [String] { parameters.map(\.field) }
    public var packageSupported: Bool { minimumPackageVersion != nil }
    public var eligibleSurfaces: [String] {
        if type == .volume { return ["edgeContinuous"] }
        if capability != .command { return [] }
        return type == .keyboardShortcut ? ["edgeStage", "edgeShuttle", "dial"] : ["edgeStage", "dial"]
    }
    /// Current discovery envelope, derived from the shared capability contract.
    public var discoveryObject: [String: Any] {
        let data = try! JSONEncoder().encode(self)
        var value = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
        if let scalarAdapterContract {
            value["scalarAdapterContract"] = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(scalarAdapterContract))
        }
        value["eligibleSurfaces"] = eligibleSurfaces
        if eligibleSurfaces.contains("edgeShuttle") {
            value["requiredForegroundBundleIdentifier"] = GestureBehaviorContract(route: .shuttleControl).requiredForegroundBundleIdentifier
        }
        value["fields"] = self.fields
        value["configurationSchema"] = self.configurationSchema
        if self.type == .windowCommand { value["commands"] = ExtensionWindowCommand.allCases.map(\.rawValue) }
        if self.type == .windowCommand || self.type == .windowLayout { value["completionObservable"] = true }
        if self.type == .raycastCommand {
            value["requiresExplicitDeeplink"] = true
            value["slotFormatVersion"] = 1
            value["launchOptions"] = ["launchType", "arguments", "context", "fallbackText"]
            value["completionObservable"] = false
        }
        return value
    }
    public var configurationSchema: [String: Any] {
        var properties: [String: Any] = ["type": ["const": type.rawValue]]
        for parameter in parameters { properties[parameter.field] = ActionRegistry.parameterSchema(parameter.kind) }
        return ["type": "object", "properties": properties, "required": ["type"] + parameters.filter(\.required).map(\.field), "additionalProperties": false]
    }
}
public enum ActionRegistry {
    static let modifierKeyCodes = Array(54...63)
    public static let bundleIdentifierPattern = "^[A-Za-z0-9][A-Za-z0-9-]*(\\.[A-Za-z0-9][A-Za-z0-9-]*)+$"
    public static let currentPackageVersion = 17
    public static let supportedPackageVersions = [currentPackageVersion]
    public static let valuePreferencesMinimumPackageVersion = currentPackageVersion
    public static let descriptors: [ActionDescriptor] = ActionKind.allCases.map(descriptor)
    public static var packageDescriptors: [ActionDescriptor] { descriptors.filter(\.packageSupported) }
    public static func descriptor(_ type: ActionKind) -> ActionDescriptor {
        let scalar = type == .volume || type == .brightness
        let version: Int?
        switch type { case .shellCommand, .appleScript: version = nil; default: version = currentPackageVersion }
        let requirement: ActionSetupRequirement
        let parameters: [ActionParameterDescriptor]
        switch type {
        case .keyboardShortcut: requirement = .foregroundApplication; parameters = [.init(field: "shortcut", kind: .keyboardShortcut)]
        case .launchApplication: requirement = .installedApplication; parameters = [.init(field: "bundleIdentifier", kind: .bundleIdentifier)]
        case .openURL: requirement = .none; parameters = [.init(field: "url", kind: .url)]
        case .localCommand: requirement = .localScript; parameters = [.init(field: "executable", kind: .executablePath), .init(field: "arguments", kind: .argumentList), .init(field: "requiredFiles", kind: .argumentList, required: false)]
        case .shellCommand: requirement = .localScript; parameters = [.init(field: "command", kind: .text), .init(field: "workingDirectory", kind: .text, required: false)]
        case .appleScript: requirement = .localScript; parameters = [.init(field: "script", kind: .text)]
        case .macOSShortcut: requirement = .namedShortcut; parameters = [.init(field: "shortcutName", kind: .text)]
        case .raycastCommand: requirement = .raycastCommand; parameters = [.init(field: "deeplink", kind: .raycastDeeplink)]
        case .windowCommand: requirement = .accessibilityWindow; parameters = [.init(field: "command", kind: .windowCommand)]
        case .windowLayout: requirement = .accessibilityWindow; parameters = [.init(field: "layout", kind: .windowLayout)]
        case .volume: requirement = .audioDevice; parameters = []
        case .brightness: requirement = .supportedDisplay; parameters = []
        }
        return .init(type: type, capability: scalar ? .scalar : .command,
            supportedRoutes: scalar ? (type == .volume ? [.continuousValue] : []) : type == .keyboardShortcut ? [.stageCommand, .shuttleControl] : [.stageCommand],
            minimumPackageVersion: version, setupRequirement: requirement,
            completionSemantics: scalar ? .valueSession : (type == .windowCommand || type == .windowLayout) ? .effectObserved : .requestAccepted,
            parameters: parameters, supportsLocalSetupSlot: type == .raycastCommand)
    }
    public static func parameterSchema(_ kind: ActionParameterDescriptor.Kind) -> [String: Any] {
        switch kind {
        case .windowCommand: return ["enum": ExtensionWindowCommand.allCases.map(\.rawValue)]
        case .windowLayout: return ["type": "object", "properties": [
            "width": ["type": "number", "minimum": 0.1, "maximum": 1],
            "height": ["type": "number", "minimum": 0.1, "maximum": 1],
            "horizontal": ["enum": ExtensionWindowLayout.Horizontal.allCases.map(\.rawValue)],
            "vertical": ["enum": ExtensionWindowLayout.Vertical.allCases.map(\.rawValue)],
            "margin": ["type": "number", "minimum": 0, "maximum": 128]],
            "required": ["width", "height", "horizontal", "vertical", "margin"], "additionalProperties": false]
        case .bundleIdentifier: return ["type": "string", "pattern": bundleIdentifierPattern + "(?![\\s\\S])"]
        case .url: return ["type": "string", "pattern": "^([hH][tT][tT][pP][sS]?://|[mM][aA][iI][lL][tT][oO]:)", "format": "uri"]
        case .executablePath: return ["type": "string", "pattern": #"^/[^\u0000-\u001F\u007F]*$"#, "maxLength": 4096]
        case .argumentList: return ["type": "array", "maxItems": 64, "items": ["type": "string", "maxLength": 4096, "pattern": #"^[^\u0000]*$"#]]
        case .text: return ["type": "string", "pattern": "\\S"]
        case .raycastDeeplink: return ["type": "string", "pattern": RaycastDeeplink.schemaPattern]
        case .keyboardShortcut:
            return ["type": "object", "properties": ["keyCode": ["type": "integer", "minimum": 0, "maximum": 127, "not": ["enum": modifierKeyCodes]],
                "modifiers": ["type": "array", "items": ["enum": ExtensionShortcutModifier.allCases.map(\.rawValue)], "uniqueItems": true],
                "display": ["type": "string", "pattern": "\\S"]], "required": ["keyCode", "modifiers", "display"], "additionalProperties": false]
        }
    }
    /// Offline syntax validation; availability and permission belong to the native host.
    public static func validURL(_ value: String) -> Bool {
        guard let url = URL(string: value), !value.contains(where: { $0.isWhitespace }),
              value.range(of: "%(?![0-9A-Fa-f]{2})", options: .regularExpression) == nil,
              let scheme = url.scheme?.lowercased() else { return false }
        switch scheme { case "http", "https": return !(url.host ?? "").isEmpty; case "mailto": return !url.path.isEmpty; default: return false }
    }
}

extension ExtensionActionConfiguration {
    public func diagnostics(path: String = "configuration") -> [ExtensionDiagnostic] {
        func issue(_ code: String, _ field: String, _ message: String) -> ExtensionDiagnostic { .init(code: code, path: path + "." + field, message: message) }
        switch self {
        case .localCommand(let executable, let arguments, let requiredFiles):
            var errors: [ExtensionDiagnostic] = []
            if !executable.hasPrefix("/") || executable.utf8.count > 4096 || executable.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
                errors.append(issue("invalid_executable", "executable", "Use an absolute executable path without control characters (at most 4096 bytes)."))
            }
            if arguments.count > 64 || arguments.contains(where: { $0.utf8.count > 4096 || $0.contains("\0") }) || arguments.reduce(0, { $0 + $1.utf8.count }) > 16384 {
                errors.append(issue("invalid_arguments", "arguments", "Use at most 64 arguments, 4096 bytes each and 16384 bytes total, without NUL."))
            }
            if requiredFiles.count > 64 || Set(requiredFiles).count != requiredFiles.count || requiredFiles.contains(where: {
                !$0.hasPrefix("/") || $0.utf8.count > 4096 || $0.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
            }) {
                errors.append(issue("invalid_required_files", "requiredFiles", "Declare at most 64 distinct absolute required-file paths without control characters."))
            }
            return errors
        case .windowCommand: return []
        case .windowLayout(let layout): return layout.isValid ? [] : [issue("invalid_window_layout", "layout", "Invalid window layout fractions or margin.")]
        case .keyboardShortcut(let shortcut):
            var errors: [ExtensionDiagnostic] = []
            if ActionRegistry.modifierKeyCodes.contains(Int(shortcut.keyCode)) { errors.append(issue("modifier_key_only", "shortcut.keyCode", "Choose a non-modifier key.")) }
            if shortcut.keyCode > 127 { errors.append(issue("invalid_key_code", "shortcut.keyCode", "Use a macOS virtual key code from 0 through 127.")) }
            if Set(shortcut.modifiers).count != shortcut.modifiers.count { errors.append(issue("duplicate_modifier", "shortcut.modifiers", "Modifiers must be unique.")) }
            if shortcut.display.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { errors.append(issue("empty_field", "shortcut.display", "Shortcut display text is required.")) }
            return errors
        case .launchApplication(let identifier):
            return identifier.range(of: ActionRegistry.bundleIdentifierPattern, options: .regularExpression) == identifier.startIndex..<identifier.endIndex
                ? [] : [issue("invalid_bundle_identifier", "bundleIdentifier", "Use a complete application bundle identifier.")]
        case .openURL(let url): return ActionRegistry.validURL(url) ? [] : [issue("invalid_url", "url", "Use an absolute HTTP, HTTPS or mailto URL.")]
        case .raycastCommand(let link):
            do { _ = try RaycastDeeplink(link); return [] }
            catch let error as ExtensionDiagnostic { return [.init(code: error.code, path: path + ".deeplink" + (error.path == "deeplink" ? "" : "." + error.path), message: error.message)] }
            catch { return [issue("invalid_deeplink", "deeplink", "Invalid Raycast command link.")] }
        case .macOSShortcut(let name): return name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [issue("empty_field", "shortcutName", "Shortcut name is required.")] : []
        case .needsLocalSetup(let type): return type == "raycastCommand" ? [] : [issue("unsupported_action", "type", "Only Raycast commands support local setup.")]
        case .volume, .brightness: return []
        }
    }
}

/// Describes host-owned scalar sessions; it does not register executable plugin providers.
public struct ScalarAdapterContract: Encodable, Equatable {
    public enum Unit: String, Codable { case normalizedFraction, wholePercent }
    public let inputUnit: Unit = .normalizedFraction
    public let displayUnit: Unit = .wholePercent
    public let displayMinimum: Double = 0
    public let displayMaximum: Double = 100
    public let capturesTargetAtSessionStart = true
    public let supportsRead = true
    public let supportsAbsoluteWrite = true
    public let restoresInitialValueWhileOwned = true
    /// Provider writes complete synchronously; consecutive mapped targets are deduplicated.
    public enum UpdatePolicy: String, Codable { case distinctMappedValues }
    public let updatePolicy: UpdatePolicy = .distinctMappedValues
    public let runtimeRegistrationAvailable = false
    public init() {}
}

extension ActionDescriptor {
    public var scalarAdapterContract: ScalarAdapterContract? {
        capability == .scalar ? .init() : nil
    }
}
