import Foundation

/// Gesture coordinates grow rightward/upward. Screen coordinates grow rightward/downward.
/// Storage order (near to far) and screen reading order are deliberately separate.
enum GestureAxis: String, Codable, CaseIterable {
    case horizontal, vertical
    var screenDirections: [GestureDirection] { self == .horizontal ? [.negative, .positive] : [.positive, .negative] }
    func screenCoordinate(_ normalized: Double) -> Double { self == .vertical ? 1 - normalized : normalized }
    func gestureTranslation(_ translation: CGSize) -> Double { self == .vertical ? -translation.height : translation.width }
}
enum GestureDirection: Int, CaseIterable {
    case negative = -1, positive = 1
    var isNegative: Bool { self == .negative }
}
