import AppKit
import SwiftUI
import SpiraExtensionKit

struct AppearanceApplicationImages {
    var resolve: (String) -> Image? = { _ in nil }
}
private struct AppearanceApplicationImagesKey: EnvironmentKey { static let defaultValue = AppearanceApplicationImages() }
extension EnvironmentValues {
    var appearanceApplicationImages: AppearanceApplicationImages {
        get { self[AppearanceApplicationImagesKey.self] }
        set { self[AppearanceApplicationImagesKey.self] = newValue }
    }
}

/// Native presentation capability, independent of portable SDK validation and action execution.
enum ActionSymbolResolver {
    static let fallbackName = "bolt.fill"
    private static let availability: NSCache<NSString, NSNumber> = {
        let cache = NSCache<NSString, NSNumber>()
        cache.countLimit = 512
        return cache
    }()
    static func isAvailable(_ name: String) -> Bool {
        guard !name.isEmpty, name == name.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        let key = name as NSString
        if let cached = availability.object(forKey: key) { return cached.boolValue }
        let exists = NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
        availability.setObject(NSNumber(value: exists), forKey: key)
        return exists
    }
    static func displayName(for name: String) -> String {
        isAvailable(name) ? name : fallbackName
    }
}

/// Existing facts normalize once for both foreground and background.
enum IconVisualState: CaseIterable, Equatable {
    case normal, selected, waiting, disabled, error
    static func resolve(error: Bool = false, enabled: Bool = true, waiting: Bool = false, selected: Bool = false) -> Self {
        if error { return .error }; if !enabled { return .disabled }; if waiting { return .waiting }
        return selected ? .selected : .normal
    }
}
struct IconVisualStyle {
    let foreground: Color
    let background: Color
    var glyphOpacity: Double = 1
}

/// Successful portable geometry only; active owners retain their own Core Graphics paths.
@MainActor final class SVGIconGeometryCache {
    static let shared = SVGIconGeometryCache()
    private final class Entry: NSObject { let icon: ExtensionSVGIcon; init(_ icon: ExtensionSVGIcon) { self.icon = icon } }
    private let values = NSCache<NSString, Entry>()
    let maximumCost: Int
    private(set) var admissions = 0
    init(maximumCost: Int = 2 * 1024 * 1024) {
        self.maximumCost = maximumCost; values.countLimit = 128; values.totalCostLimit = maximumCost
    }
    static func cost(_ icon: ExtensionSVGIcon) -> Int {
        var operations = 0, scalars = 4
        for path in icon.paths {
            operations += path.commands.count
            for command in path.commands {
                switch command {
                case .move, .line: scalars += 2
                case .quadratic: scalars += 4
                case .cubic: scalars += 6
                case .close: break
                }
            }
        }
        return icon.source.utf8.count + 64 + 16 * icon.paths.count + 16 * operations + 8 * scalars
    }
    func geometry(_ icon: ExtensionSVGIcon) -> ExtensionSVGIcon {
        if let found = values.object(forKey: icon.source as NSString) { return found.icon }
        let cost = Self.cost(icon)
        if cost <= maximumCost { values.setObject(Entry(icon), forKey: icon.source as NSString, cost: cost); admissions += 1 }
        return icon
    }
    func removeAll() { values.removeAllObjects() }
}

/// Prepared per-presentation paths survive eviction from the shared portable geometry cache.
struct PreparedIconGeometry {
    private(set) var paths: [String: SpiraSVGGeometry] = [:]
    @MainActor mutating func prepare(_ icons: [ExtensionIcon]) {
        let sources = Set(icons.compactMap { icon -> String? in if case .svg(let value) = icon { return value.source }; return nil })
        paths = paths.filter { sources.contains($0.key) }
        for icon in icons {
            if case .svg(let value) = icon, paths[value.source] == nil {
                paths[value.source] = SpiraSVGGeometry(SVGIconGeometryCache.shared.geometry(value))
            }
        }
    }
    func value(for icon: ExtensionIcon) -> SpiraSVGGeometry? {
        if case .svg(let value) = icon { return paths[value.source] }; return nil
    }
}

private struct PreparedIconGeometryKey: EnvironmentKey { static let defaultValue = PreparedIconGeometry() }
extension EnvironmentValues {
    var preparedIconGeometry: PreparedIconGeometry {
        get { self[PreparedIconGeometryKey.self] }
        set { self[PreparedIconGeometryKey.self] = newValue }
    }
}

struct SpiraIcon: View {
    let icon: ExtensionIcon
    let size: CGFloat
    var foreground: Color? = nil
    var prepared: SpiraSVGGeometry? = nil
    var targetApplication: String? = nil
    @Environment(\.preparedIconGeometry) private var activeGeometry
    @State private var geometry: SpiraSVGGeometry?
    @Environment(\.appearanceApplicationImages) private var applications
    init(_ icon: ExtensionIcon, size: CGFloat = 18, foreground: Color? = nil, prepared: SpiraSVGGeometry? = nil) {
        self.icon = icon; self.size = size; self.foreground = foreground; self.prepared = prepared
    }
    init(_ name: String, size: CGFloat = 18, foreground: Color? = nil) { self.init(.systemSymbol(name), size: size, foreground: foreground) }
    func automaticApplication(_ id: String?) -> Self { var copy = self; copy.targetApplication = id; return copy }
    init(action: SpiraAction, size: CGFloat = 18, foreground: Color? = nil) {
        self.init(action.icon, size: size, foreground: foreground)
        if action.appearance.icon == nil, case .launchApplication(let id) = action.configuration { targetApplication = id }
    }
    @ViewBuilder var body: some View {
        Group {
            if let targetApplication, let image = applications.resolve(targetApplication) {
                image.resizable().aspectRatio(contentMode: .fit).frame(width: size, height: size)
            } else {
                switch icon {
                case .systemSymbol(let name):
                    if let foreground { symbol(name).foregroundStyle(foreground) } else { symbol(name) }
                case .svg:
                    if let value = prepared ?? activeGeometry.value(for: icon) ?? geometry { SpiraSVGPathView(geometry: value, size: size, foreground: foreground ?? .primary) }
                    else { Color.clear.frame(width: size, height: size) }
                }
            }
        }.onAppear(perform: prepare).onChange(of: source) { prepare() }
    }
    private var source: String? { if case .svg(let value) = icon { return value.source }; return nil }
    private func prepare() {
        if case .svg(let value) = icon, prepared == nil, activeGeometry.value(for: icon) == nil { geometry = SpiraSVGGeometry(SVGIconGeometryCache.shared.geometry(value)) }
        else { geometry = nil }
    }
    private func symbol(_ name: String) -> some View {
        Image(systemName: ActionSymbolResolver.displayName(for: name)).font(.system(size: size)).frame(width: size, height: size)
    }
}

extension AppearanceColor {
    var swiftUIColor: Color {
        let value = UInt32(hex.dropFirst(), radix: 16)!
        return Color(.sRGB, red: Double((value >> 16) & 255) / 255,
            green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255, opacity: 1)
    }
}
