import Foundation

/// Opaque platform-owned target retained for the admitted interaction.
protocol ActionWindowCapture: AnyObject {}

/// Immutable execution target captured once by App composition.
struct ActionContext {
    var latency: InputTrace? = nil
    let frontmostPID: pid_t?
    let frontmostBundleIdentifier: String?
    let windowCapture: (any ActionWindowCapture)?

    init(frontmostPID: pid_t?, frontmostBundleIdentifier: String?, windowCapture: (any ActionWindowCapture)? = nil) {
        self.frontmostPID = frontmostPID
        self.frontmostBundleIdentifier = frontmostBundleIdentifier
        self.windowCapture = windowCapture
    }
}
