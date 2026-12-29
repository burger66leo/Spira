import AppKit

/// Reads application context; profile resolution belongs to SpiraConfiguration.
enum FrontmostApplication {
    static var bundleIdentifier: String? { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
}
