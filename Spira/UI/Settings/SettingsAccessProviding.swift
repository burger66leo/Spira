import Observation

/// Presentation-facing permission/status contract. Implementations own platform access.
@MainActor protocol SettingsAccessProviding: AnyObject, Observable {
    var inputMonitoring: Bool { get }
    var accessibility: Bool { get }
    var eventTapRunning: Bool { get }
    var touchInputRunning: Bool { get }
    func refresh()
    func requestInputMonitoring()
    func requestAccessibility()
}
