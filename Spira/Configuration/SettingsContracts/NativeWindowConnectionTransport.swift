import Foundation

/// Owner-provided readiness only; preview defaults are inert.
struct NativeWindowConnectionTransport {
    var permitted: () -> Bool? = { nil }
    static let unavailable = Self()
}
