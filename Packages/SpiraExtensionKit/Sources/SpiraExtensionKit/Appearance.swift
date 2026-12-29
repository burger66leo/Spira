import Foundation

/// An opaque sRGB accent. The wire value is always uppercase #RRGGBB.
public struct AppearanceColor: Codable, Equatable, Hashable, Sendable {
    public let hex: String

    public init(_ hex: String) throws {
        self.hex = try Self.canonical(hex, path: "color")
    }

    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        hex = try Self.canonical(value, path: wirePath(decoder.codingPath))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hex)
    }

    private static func canonical(_ value: String, path: String) throws -> String {
        let bytes = Array(value.utf8)
        guard bytes.count == 7, bytes.first == 35,
              bytes.dropFirst().allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }) else {
            throw ExtensionDiagnostic(code: "invalid_color", path: path, message: "Use an opaque sRGB color in #RRGGBB form.")
        }
        return value.uppercased()
    }
}

/// Counts original SVG UTF-8 bytes per stored occurrence, including disabled content.
public struct ExtensionIconBudget {
    public static let maximumBytes = 1_048_576
    public private(set) var usedBytes = 0
    public init() {}
    public mutating func include(_ icon: ExtensionIcon?, path: String = "icon") throws {
        guard let icon else { return }
        if let issue = icon.diagnostics(path: path).first { throw issue }
        guard case .svg(let image) = icon else { return }
        let (total, overflow) = usedBytes.addingReportingOverflow(image.source.utf8.count)
        guard !overflow, total <= Self.maximumBytes else {
            throw ExtensionDiagnostic(code: "icon_budget_exceeded", path: path, message: "Stored SVG sources must total at most 1 MiB.")
        }
        usedBytes = total
    }
}

/// One complete opaque sRGB pair. Absence is represented by an optional palette,
/// never by a partial pair or captured host defaults.
public struct AppearancePalette: Codable, Equatable, Hashable, Sendable {
    public let foreground: AppearanceColor
    public let background: AppearanceColor

    public init(foreground: AppearanceColor, background: AppearanceColor) throws {
        try self.init(foreground: foreground, background: background, path: "palette")
    }
    private init(foreground: AppearanceColor, background: AppearanceColor, path: String) throws {
        let a = Self.luminance(foreground), b = Self.luminance(background)
        guard (max(a, b) + 0.05) / (min(a, b) + 0.05) >= 3 else {
            throw ExtensionDiagnostic(code: "invalid_palette", path: path, message: "Foreground and background require at least 3:1 sRGB contrast.")
        }
        self.foreground = foreground; self.background = background
    }
    private enum CodingKeys: String, CodingKey { case foreground, background }
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, ["foreground", "background"])
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(foreground: container.decode(AppearanceColor.self, forKey: .foreground),
                      background: container.decode(AppearanceColor.self, forKey: .background), path: wirePath(decoder.codingPath))
    }
    private static func luminance(_ color: AppearanceColor) -> Double {
        let value = UInt32(color.hex.dropFirst(), radix: 16)!
        let channels = [16, 8, 0].map { shift -> Double in
            let channel = Double((value >> shift) & 255) / 255
            return channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return channels[0] * 0.2126 + channels[1] * 0.7152 + channels[2] * 0.0722
    }
}
