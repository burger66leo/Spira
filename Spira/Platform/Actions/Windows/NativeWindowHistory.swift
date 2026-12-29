import Foundation

/// Worker-owned bounded restore state. Desktop frames prove ownership; fullscreen state
/// survives macOS continuing its Space animation after the AX state change.
final class NativeWindowHistory {
    struct Entry {
        let target: NativeWindowTarget
        let baseline: CGRect
        var placed: CGRect
        var touched: TimeInterval
        var fullScreen = false
    }
    private(set) var entries: [Entry] = []
    let limit: Int
    let clock: () -> TimeInterval
    init(limit: Int, clock: @escaping () -> TimeInterval) { self.limit = max(1, limit); self.clock = clock }
    func remove(target: NativeWindowTarget) { entries.removeAll { $0.target == target } }
    func purge(pid: pid_t? = nil) {
        entries.removeAll { pid == $0.target.pid || clock() - $0.touched >= 600 }
    }
    func entry(for target: NativeWindowTarget) -> Entry? { entries.first { $0.target == target } }
    func ownedEntry(for target: NativeWindowTarget, frame: CGRect, fullScreen: Bool) -> Entry? {
        guard let entry = entry(for: target), clock() - entry.touched < 600,
              owns(entry, frame: frame, fullScreen: fullScreen) else { return nil }
        return entry
    }
    func record(target: NativeWindowTarget, baseline: CGRect, placed: CGRect, fullScreen: Bool = false) {
        remove(target: target)
        entries.append(.init(target: target, baseline: baseline, placed: placed, touched: clock(), fullScreen: fullScreen))
        if entries.count > limit { entries.removeFirst(entries.count - limit) }
    }
    private func owns(_ entry: Entry, frame: CGRect, fullScreen: Bool) -> Bool {
        // macOS may continue adjusting a fullscreen frame after AXFullScreen changes.
        // Desktop ownership still requires an exact placement match to reject manual moves.
        entry.fullScreen == fullScreen && (fullScreen || WindowGeometry.matches(frame, entry.placed))
    }
}
