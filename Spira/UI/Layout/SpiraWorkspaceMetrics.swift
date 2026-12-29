import Foundation

/// Content-area sizes in points, excluding the native window title bar.
struct SpiraWorkspaceMetrics {
    static let minimumContentSize = CGSize(width: 1024, height: 700)
    static let defaultContentSize = CGSize(width: 1180, height: 800)
    static let navigationRailWidth: CGFloat = 80
    // Reserve the native traffic lights only within the navigation column.
    static let windowControlsHeight: CGFloat = 32

    let size: CGSize
    let sidebarWidth: CGFloat
    let detailWidth: CGFloat

    init(size: CGSize, sidebarWidth: CGFloat? = nil, detailWidth: CGFloat? = nil,
         hasSidebar: Bool = true, hasDetail: Bool = true) {
        self.size = size
        let growth = max(0, size.width - Self.minimumContentSize.width) / 156
        self.sidebarWidth = hasSidebar ? (sidebarWidth ?? min(220, 180 + 25 * growth)) : 0
        self.detailWidth = hasDetail ? (detailWidth ?? min(360, 320 + 10 * growth)) : 0
    }
    var contentWidth: CGFloat {
        max(0, size.width - sidebarWidth - detailWidth - (sidebarWidth > 0 ? 1 : 0) - (detailWidth > 0 ? 1 : 0))
    }
    var isCompact: Bool { size.width < 1180 || size.height < 760 }
    var contentPadding: CGFloat { isCompact ? 16 : 24 }
    var contentSpacing: CGFloat { isCompact ? 12 : 20 }
    var canvasWidth: CGFloat { max(0, min(520, contentWidth - 2 * contentPadding)) }
    var dialScale: CGFloat { min(1, max(0.84, min(canvasWidth / 390, (size.height - 360) / 440))) }
}
