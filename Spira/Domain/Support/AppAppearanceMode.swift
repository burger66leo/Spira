import Foundation

enum AppAppearanceMode: String, CaseIterable, Identifiable {
    case automatic, light, dark

    var id: String { rawValue }
}
