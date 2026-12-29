import Foundation

/// Exact execution restrictions; no permissions, App discovery or filesystem access.
public enum ExecutionScope: Codable, Equatable, Hashable {
    case universal
    case applications(bundleIdentifiers: [String])

    public static func validBundleIdentifier(_ id: String) -> Bool {
        id.range(of: ActionRegistry.bundleIdentifierPattern, options: .regularExpression) == id.startIndex..<id.endIndex
    }
    public var bundleIdentifiers: [String]? { if case .applications(let ids) = self { return ids.sorted() }; return nil }
    public var isValid: Bool {
        guard case .applications(let ids) = self else { return true }
        return !ids.isEmpty && Set(ids).count == ids.count && ids.allSatisfy(Self.validBundleIdentifier)
    }
    public func allows(destination id: String?) -> Bool {
        guard isValid else { return false }
        switch self { case .universal: return true; case .applications(let ids): return id.map { ids.contains($0) } ?? false }
    }
    public func allows(foreground id: String?) -> Bool { allows(destination: id) }
    public func combined(with other: Self) throws -> Self {
        guard isValid, other.isValid else { throw invalid() }
        switch (self, other) {
        case (.universal, _): return other
        case (_, .universal): return self
        case (.applications(let a), .applications(let b)):
            let ids = Set(a).intersection(b).sorted()
            guard !ids.isEmpty else { throw ExtensionDiagnostic(code: "incompatible_execution_scope", path: "scope", message: "The content has no compatible App restriction.") }
            return .applications(bundleIdentifiers: ids)
        }
    }
    public static func == (a: Self, b: Self) -> Bool {
        switch (a, b) { case (.universal, .universal): return true; case (.applications(let a), .applications(let b)): return a.sorted() == b.sorted(); default: return false }
    }
    public func hash(into hasher: inout Hasher) {
        switch self { case .universal: hasher.combine(0); case .applications(let ids): hasher.combine(1); hasher.combine(ids.sorted()) }
    }
    private enum CodingKeys: String, CodingKey { case kind, bundleIdentifiers }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .kind) {
        case "universal": try checkFields(decoder, ["kind"]); self = .universal
        case "applications": try checkFields(decoder, ["kind", "bundleIdentifiers"]); self = .applications(bundleIdentifiers: try c.decode([String].self, forKey: .bundleIdentifiers))
        default: throw Self.universal.invalid()
        }
        guard isValid else { throw invalid() }
    }
    public func encode(to encoder: Encoder) throws {
        guard isValid else { throw invalid() }
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .universal: try c.encode("universal", forKey: .kind)
        case .applications(let ids): try c.encode("applications", forKey: .kind); try c.encode(ids.sorted(), forKey: .bundleIdentifiers)
        }
    }
    private func invalid() -> ExtensionDiagnostic { .init(code: "invalid_execution_scope", path: "scope", message: "Use universal or a nonempty set of distinct exact App identifiers.") }
}
