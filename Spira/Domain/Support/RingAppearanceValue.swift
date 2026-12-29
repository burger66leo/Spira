import CoreGraphics
import Foundation

/// Visual geometry only; physical rotation settings live elsewhere.
enum RingAppearance: String, CaseIterable, Identifiable {
    case compact, balanced, relaxed
    var id: String { rawValue }
    var radius: CGFloat {
        switch self { case .compact: return 100; case .balanced: return 112; case .relaxed: return 124 }
    }
    var bubbleDiameter: CGFloat {
        switch self { case .compact: return 34; case .balanced: return 38; case .relaxed: return 42 }
    }
    var pivotDiameter: CGFloat {
        switch self { case .compact: return 46; case .balanced: return 50; case .relaxed: return 54 }
    }
    var labelOffset: CGFloat { pivotDiameter / 2 + 19 }
    var iconSize: CGFloat { bubbleDiameter * 0.44 }
}
