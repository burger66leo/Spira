import Foundation

/// SwiftUI fits one model stage into the available canvas. Screen-space controls do not scale.
enum TrackpadCanvasLayout {
    static let aspectRatio: CGFloat = 1.4
    static let inset: CGFloat = 24

    static func size(in available: CGSize) -> CGSize {
        guard available.width.isFinite, available.height.isFinite else { return .zero }
        let width = max(0, available.width - inset * 2)
        let height = max(0, available.height - inset * 2)
        let fittedWidth = min(width, height * aspectRatio)
        return CGSize(width: fittedWidth, height: fittedWidth / aspectRatio)
    }
}
