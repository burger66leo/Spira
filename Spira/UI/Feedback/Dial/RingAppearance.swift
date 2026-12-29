import Foundation

extension RingAppearance {
    var title: LocalizedStringResource {
        switch self {
        case .compact: return L10n.Enums.compact
        case .balanced: return L10n.Enums.balanced
        case .relaxed: return L10n.Enums.roomy
        }
    }
}
