import Foundation
import CoreFoundation
import Darwin

/// Native UserDefaults access. Reads normalize invalid data without rewriting it.
struct PreferenceStore {
    let defaults: UserDefaults
    init(defaults: UserDefaults = Self.liveDefaults) { self.defaults = defaults }

    /// Explicit, fail-closed Debug launch boundary shared by the App and its helper.
    static let acceptanceRoot: URL? = {
        do {
#if DEBUG
            return try acceptanceDirectory(environment: ProcessInfo.processInfo.environment, debugBuild: true)
#else
            return try acceptanceDirectory(environment: ProcessInfo.processInfo.environment, debugBuild: false)
#endif
        } catch { fatalError("Invalid isolated physical acceptance launch: \(error)") }
    }()
    static let liveDefaults: UserDefaults = {
        guard let root = acceptanceRoot else { return .standard }
        return UserDefaults(suiteName: acceptanceDomain(root))!
    }()
    static func acceptanceDomain(_ root: URL) -> String { "SpiraPhysicalAcceptance." + root.lastPathComponent }
    static func acceptanceDirectory(environment: [String: String], debugBuild: Bool) throws -> URL? {
        guard let path = environment["SPIRA_ACCEPTANCE_ROOT"] else { return nil }
        guard debugBuild, path.hasPrefix("/"), UUID(uuidString: URL(fileURLWithPath: path).lastPathComponent) != nil else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        let root = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        let attributes = try FileManager.default.attributesOfItem(atPath: root.path)
        guard root.path == root.resolvingSymlinksInPath().path,
              attributes[.type] as? FileAttributeType == .typeDirectory,
              (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
              (attributes[.posixPermissions] as? NSNumber)?.intValue == 0o700 else { throw CocoaError(.fileReadNoPermission) }
        return root
    }

    func value(_ preference: AppPreference) -> PreferenceValue {
        guard let object = defaults.object(forKey: preference.key) else { return preference.defaultValue }
        let value: PreferenceValue?
        switch preference.defaultValue {
        case .boolean:
            if let number = object as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() { value = .boolean(number.boolValue) }
            else { value = nil }
        case .number:
            if let number = object as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() { value = .number(number.doubleValue) }
            else { value = nil }
        case .text: value = (object as? String).map(PreferenceValue.text)
        }
        return preference.normalized(value)
    }
    func bool(_ preference: AppPreference) -> Bool {
        guard case .boolean(let value) = value(preference) else { preconditionFailure("Not a Boolean preference") }
        return value
    }
    func number(_ preference: AppPreference) -> Double {
        guard case .number(let value) = value(preference) else { preconditionFailure("Not a number preference") }
        return value
    }
    func text(_ preference: AppPreference) -> String {
        guard case .text(let value) = value(preference) else { preconditionFailure("Not a text preference") }
        return value
    }
    func enumValue<Value: RawRepresentable>(_ preference: AppPreference, as type: Value.Type) -> Value where Value.RawValue == String {
        guard let value = Value(rawValue: text(preference)) else { preconditionFailure("Preference enum does not match its definition") }
        return value
    }
    func write(_ value: PreferenceValue, for preference: AppPreference) throws {
        guard preference.accepts(value) else { throw PreferenceError.invalidValue }
        switch value {
        case .boolean(let value): defaults.set(value, forKey: preference.key)
        case .number(let value): defaults.set(value, forKey: preference.key)
        case .text(let value): defaults.set(value, forKey: preference.key)
        }
    }
    var onboardingVersion: Int? {
        let version = Int(number(.onboardingVersion))
        return version == 0 ? nil : version
    }
}
