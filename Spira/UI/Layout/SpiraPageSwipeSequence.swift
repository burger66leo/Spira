import Foundation

/// One physical scroll sequence can claim at most one Back. Momentum never starts a visit.
struct SpiraPageSwipeSequence {
    enum Axis { case pending, horizontal, rejected }
    private(set) var axis = Axis.pending
    private(set) var x: CGFloat = 0
    private var y: CGFloat = 0
    private(set) var progress: CGFloat = 0
    mutating func move(x dx: CGFloat, y dy: CGFloat, width: CGFloat) -> Bool {
        guard axis != .rejected else { return false }
        x += dx; y += dy
        if axis == .pending, max(abs(x), abs(y)) >= 8 {
            axis = x > 0 && x > abs(y) * 1.5 ? .horizontal : .rejected
        }
        guard axis == .horizontal else { return false }
        progress = min(1, max(0, x / max(1, width)))
        return true
    }
    var commits: Bool { axis == .horizontal && progress >= 0.3 }
}
