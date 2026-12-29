import Foundation
import SpiraExtensionKit

/// Source-independent authored appearance captured when content is applied.
struct ContentAppearanceState: Codable, Equatable {
    var icon: ExtensionIcon?
    var palette: AppearancePalette?
    init(icon: ExtensionIcon? = nil, palette: AppearancePalette? = nil) {
        self.icon = icon; self.palette = palette
    }
    static func captured(item: ExtensionIcon?, package: ExtensionManifest, operation: Bool) -> Self {
        .init(icon: operation ? item : item ?? package.icon, palette: package.palette)
    }
    private enum CodingKeys: String, CodingKey { case icon, palette }
    init(from decoder: Decoder) throws {
        try checkNativeFields(decoder, ["icon", "palette"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        icon = c.contains(.icon) ? try c.decode(ExtensionIcon.self, forKey: .icon) : nil
        palette = c.contains(.palette) ? try c.decode(AppearancePalette.self, forKey: .palette) : nil
    }
}

extension ActionKind {
    var defaultIconSymbol: String {
        switch self {
        case .keyboardShortcut: "keyboard"
        case .launchApplication: "app"
        case .openURL: "link"
        case .shellCommand, .localCommand: "terminal"
        case .appleScript: "applescript"
        case .macOSShortcut: "square.stack.3d.up"
        case .raycastCommand: "bolt.fill"
        case .windowCommand, .windowLayout: "macwindow"
        case .volume: "speaker.wave.2"
        case .brightness: "sun.max"
        }
    }
}
