import Foundation

public enum ConfigurationControlOperation: String, Codable {
    case read, export, diff, apply, describeGesture, tuneGesture
}

public struct ConfigurationControlRequest: Codable {
    public var id: String
    public var operation: ConfigurationControlOperation
    public var configuration: Data?
    public var expectedRevision: String?
    public var deadline: Date
    public var gesture: GestureControlTarget?

    public init(operation: ConfigurationControlOperation, configuration: Data? = nil,
                expectedRevision: String? = nil, timeout: TimeInterval = 5, gesture: GestureControlTarget? = nil) {
        id = UUID().uuidString
        self.operation = operation
        self.configuration = configuration
        self.expectedRevision = expectedRevision
        deadline = Date().addingTimeInterval(timeout)
        self.gesture = gesture
    }
}

public struct ConfigurationControlDiagnostic: Codable, Error, LocalizedError {
    public var code: String
    public var path: String
    public var message: String
    public init(code: String, path: String = "", message: String) {
        self.code = code; self.path = path; self.message = message
    }
    public var errorDescription: String? { message }
}

public struct ConfigurationControlResponse: Codable {
    public var id: String
    public var success: Bool
    public var revision: String?
    public var configuration: Data?
    public var changedPaths: [String]
    public var diagnostic: ConfigurationControlDiagnostic?
    public var gesture: GestureControlDescription?
    public init(id: String, success: Bool, revision: String? = nil, configuration: Data? = nil,
                changedPaths: [String] = [], diagnostic: ConfigurationControlDiagnostic? = nil, gesture: GestureControlDescription? = nil) {
        self.id = id; self.success = success; self.revision = revision
        self.configuration = configuration; self.changedPaths = changedPaths; self.diagnostic = diagnostic
        self.gesture = gesture
    }
}

public struct ConfigurationControlAvailability: Codable {
    public var updatedAt: Date
    public init(updatedAt: Date = Date()) { self.updatedAt = updatedAt }
}

/// JSON-pointer paths provide a bounded, machine-readable structural diff.
public enum ConfigurationJSONDiff {
    public static func changedPaths(from before: Data, to after: Data) throws -> [String] {
        let old = try JSONSerialization.jsonObject(with: before, options: [.fragmentsAllowed])
        let new = try JSONSerialization.jsonObject(with: after, options: [.fragmentsAllowed])
        var paths: [String] = []
        func compare(_ left: Any, _ right: Any, _ path: String) {
            if let a = left as? [String: Any], let b = right as? [String: Any] {
                for key in Set(a.keys).union(b.keys).sorted() {
                    let escaped = key.replacingOccurrences(of: "~", with: "~0").replacingOccurrences(of: "/", with: "~1")
                    let next = path + "/" + escaped
                    if let l = a[key], let r = b[key] { compare(l, r, next) }
                    else { paths.append(next) }
                }
            } else if let a = left as? [Any], let b = right as? [Any] {
                if a.count != b.count { paths.append(path) }
                else { for index in a.indices { compare(a[index], b[index], path + "/" + String(index)) } }
            } else if !NSDictionary(dictionary: ["value": left]).isEqual(to: ["value": right]) {
                paths.append(path)
            }
        }
        compare(old, new, "")
        return paths
    }
}
