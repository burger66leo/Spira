import Foundation

struct TrackpadExpansionState {
    static let duration = 0.20
    private(set) var selectionID: String?
    private(set) var progress = 0.0
    private var elapsed = duration
    private var start = 0.0
    private var target = 0.0

    mutating func select(_ id: String?, reduceMotion: Bool) {
        let next = id == nil ? 0.0 : 1.0
        guard selectionID != id else {
            if reduceMotion { progress = next; elapsed = Self.duration }
            return
        }
        let switchingEdges = selectionID != nil && id != nil
        selectionID = id
        target = next
        start = switchingEdges ? 0 : progress
        progress = reduceMotion ? next : start
        elapsed = reduceMotion ? Self.duration : 0
    }
    @discardableResult mutating func advance(seconds: Double) -> Bool {
        guard seconds.isFinite, seconds > 0 else { return elapsed < Self.duration }
        elapsed = min(Self.duration, elapsed + seconds)
        let t = elapsed / Self.duration
        let eased = t * t * (3 - 2 * t)
        progress = start + (target - start) * eased
        return elapsed < Self.duration
    }
}
