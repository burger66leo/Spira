import Foundation

/// Canvas renders offscreen hosts whose windows need not be reported as visible.
enum TrackpadRenderingVisibility {
    static func shouldRender(preview: Bool, hasWindow: Bool, windowVisible: Bool, hidden: Bool) -> Bool {
        preview || (hasWindow && windowVisible && !hidden)
    }
}
