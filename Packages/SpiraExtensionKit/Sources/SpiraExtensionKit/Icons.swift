import Foundation

/// Portable authored identity: a symbol or a validated monochrome outlined SVG.
public enum ExtensionIcon: Equatable, Codable, ExpressibleByStringLiteral {
    case systemSymbol(String)
    case svg(ExtensionSVGIcon)
    public init(stringLiteral value: String) { self = .systemSymbol(value) }
    public var symbolName: String? { if case .systemSymbol(let name) = self { return name }; return nil }
    public var isEmpty: Bool { if case .systemSymbol(let name) = self { return name.isEmpty }; return false }
    public init(from decoder: Decoder) throws {
        if let name = try? decoder.singleValueContainer().decode(String.self) { self = .systemSymbol(name); return }
        self = .svg(try ExtensionSVGIcon(from: decoder))
    }
    public func encode(to encoder: Encoder) throws {
        switch self {
        case .systemSymbol(let name): var c = encoder.singleValueContainer(); try c.encode(name)
        case .svg(let image): try image.encode(to: encoder)
        }
    }
    public func diagnostics(path: String = "icon", allowEmptySymbol: Bool = false) -> [ExtensionDiagnostic] {
        if case .systemSymbol(let name) = self, !allowEmptySymbol && name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return [.init(code: "empty_field", path: path, message: "A nonempty symbol is required.")]
        }
        return [] // SVG source/geometry are immutable and validated by construction.
    }
}
