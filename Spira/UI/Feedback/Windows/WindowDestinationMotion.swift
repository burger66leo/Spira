import Foundation

/// Short, non-spring frame interpolation shared by native preview and component previews.
struct WindowDestinationMotion {
    static let duration: TimeInterval = 0.16
    let from: CGRect
    let to: CGRect
    let startedAt: TimeInterval

    func progress(at time: TimeInterval) -> CGFloat {
        CGFloat(min(1, max(0, (time - startedAt) / Self.duration)))
    }
    func frame(at time: TimeInterval) -> CGRect {
        let t = progress(at: time)
        let eased = 1 - pow(1 - t, 3)
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * eased }
        return CGRect(x: mix(from.minX, to.minX), y: mix(from.minY, to.minY),
                      width: mix(from.width, to.width), height: mix(from.height, to.height))
    }
}
