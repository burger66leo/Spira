import Foundation

public struct ExtensionPackageValidator {
    public init() {}
    public static func validate(_ package: ExtensionPackage) -> [ExtensionDiagnostic] { Self().validate(package) }
    public func validate(_ package: ExtensionPackage) -> [ExtensionDiagnostic] { PackageUnitValidation.validate(package) }
    static func matches(_ value: String, _ pattern: String) -> Bool { value.range(of: pattern, options: .regularExpression) == value.startIndex..<value.endIndex }
    public static func validPackageID(_ id: String) -> Bool { matches(id, "^[a-z][a-z0-9-]*(\\.[a-z][a-z0-9-]*)+$") && !id.hasPrefix("spira.") }
    static func validLocalID(_ id: String) -> Bool { matches(id, "^[A-Za-z0-9][A-Za-z0-9._-]*$") }
    public static func validGesturePath(_ path: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        return !path.contains("\\") && !path.contains(":") && !path.contains("\0") && path.hasSuffix(".json") && path != "manifest.json" && !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." || $0.hasPrefix(".") })
    }
}

// SemVer precedence deliberately ignores build metadata; equal precedence cannot replace installed code/data.
public struct SemanticVersion: Comparable {
    let core: [Int]; let prerelease: [String]
    public init?(_ string: String) {
        guard ExtensionPackageValidator.matches(string, "^(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)(-[0-9A-Za-z-]+(\\.[0-9A-Za-z-]+)*)?(\\+[0-9A-Za-z-]+(\\.[0-9A-Za-z-]+)*)?$") else { return nil }
        let withoutBuild = string.split(separator: "+")[0]
        let pieces = withoutBuild.split(separator: "-", maxSplits: 1)
        let numbers = pieces[0].split(separator: ".").compactMap { Int($0) }
        guard numbers.count == 3 else { return nil }
        core = numbers; prerelease = pieces.count == 2 ? pieces[1].split(separator: ".").map(String.init) : []
        if prerelease.contains(where: { $0.allSatisfy(\.isNumber) && $0.count > 1 && $0.first == "0" }) { return nil }
    }
    public static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.core != rhs.core { return lhs.core.lexicographicallyPrecedes(rhs.core) }
        if lhs.prerelease.isEmpty { return false }; if rhs.prerelease.isEmpty { return true }
        for (a, b) in zip(lhs.prerelease, rhs.prerelease) where a != b {
            let an = a.allSatisfy(\.isNumber), bn = b.allSatisfy(\.isNumber)
            if an && bn { return a.count == b.count ? a < b : a.count < b.count }
            if an != bn { return an }; return a < b
        }
        return lhs.prerelease.count < rhs.prerelease.count
    }
}

extension ExtensionAction {
    func contentDiagnostics(path ap: String) -> [ExtensionDiagnostic] {
        var result: [ExtensionDiagnostic] = []
        func text(_ value: String) -> Bool { !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        func issue(_ code: String, _ path: String, _ message: String) { result.append(.init(code: code, path: path, message: message)) }
        let action = self
        if !text(action.name) { issue("empty_field", ap + ".name", "Action name is required.") }
        if let title = action.title {
            if !text(title["en"] ?? "") { issue("missing_english", ap + ".title.en", "English title is required.") }
            for (locale, value) in title where !text(locale) || !text(value) { issue("empty_translation", ap + ".title." + locale, "Locale and title must be nonempty.") }
        }
        if let icon = action.icon { result += icon.diagnostics(path: ap + ".icon") }
        if let slot = action.slot {
            if slot.capability != "oneShot" || action.configuration.isContinuous { issue("capability_mismatch", ap + ".slot.capability", "Slots support only one-shot actions.") }
            if slot.provider != "raycast" || action.configuration.type != "raycastCommand" { issue("provider_mismatch", ap + ".slot.provider", "Raycast slots require Raycast command configuration.") }
            for (field, values) in [("title", slot.title), ("summary", slot.summary)] {
                if !text(values["en"] ?? "") { issue("missing_english", ap + ".slot." + field + ".en", "English text is required.") }
                for (locale, value) in values where !text(value) || locale.isEmpty { issue("empty_translation", ap + ".slot." + field + "." + locale, "Locale and translation must be nonempty.") }
            }
        }
        result += action.configuration.diagnostics(path: ap + ".configuration")
        if case .needsLocalSetup = action.configuration {
            if action.isEnabled { issue("unbound_action_enabled", ap + ".isEnabled", "Unbound actions must be disabled until locally configured.") }
            if action.slot == nil { issue("missing_setup_slot", ap + ".slot", "Unbound actions require a local setup slot.") }
        }
        return result
    }
}
