import Foundation

/// Shared measurement contract for content, rail rendering and drag adapters.
struct TrackFeedbackLayout {
    let axis: GestureAxis
    let stageCounts: TrackStageCounts
    var stageCount: Int { stageCounts.total }
    var maxStagesPerSide: Int { stageCounts.maximum }
    let isTap: Bool
    static let outerInset = FeedbackContentLayout.outerInset
    static let headerSpacing = FeedbackContentLayout.spacing
    var vertical: Bool { axis == .vertical && !isTap }
    var sliding: Bool { !isTap }
    var stageExtent: CGFloat { TrackRailGeometry.stageExtent(maxStagesPerSide: maxStagesPerSide) }
    var contentSize: CGSize {
        if isTap { return CGSize(width: 260, height: 132) }
        if stageCount > 0 {
            return vertical ? CGSize(width: 148, height: stageExtent + 120)
                : CGSize(width: stageExtent + Self.outerInset * 2 + horizontalPadding * 2, height: 132)
        }
        return vertical ? CGSize(width: 148, height: 300) : CGSize(width: 340, height: 132)
    }
    var horizontalPadding: CGFloat { sliding ? (vertical ? 6 : 12) : (vertical ? 20 : 28) }
    var verticalPadding: CGFloat { sliding ? (vertical ? 12 : 6) : 20 }
    var railSize: CGSize {
        vertical ? CGSize(width: TrackRailGeometry.breadth, height: stageCount > 0 ? stageExtent : 180)
            : CGSize(width: contentSize.width - Self.outerInset * 2 - horizontalPadding * 2,
                     height: TrackRailGeometry.breadth)
    }
    var railInset: CGFloat { stageCount == 0 ? TrackRailGeometry.continuousInset : TrackRailGeometry.inset }
    var travelLength: CGFloat { (vertical ? railSize.height : railSize.width) - railInset * 2 }
    /// Top-left content coordinates; shared with the window's pointer anchor.
    var interactionCenter: CGPoint {
        let headerHeight = FeedbackContentLayout.headerHeight(arrangement: vertical ? .stacked : .inline)
        return CGPoint(x: contentSize.width / 2,
                       y: contentSize.height / 2 + (headerHeight + Self.headerSpacing) / 2)
    }
    var tapIndicatorFrame: CGRect { CGRect(x: contentSize.width / 2 - 24, y: 64, width: 48, height: 48) }
    var railFrame: CGRect {
        CGRect(x: capsuleFrame.minX + horizontalPadding, y: capsuleFrame.minY + verticalPadding,
               width: railSize.width, height: railSize.height)
    }
    var contentLayout: FeedbackContentLayout {
        .init(contentSize: contentSize, controlFrame: capsuleFrame, interactionAnchor: interactionCenter,
              arrangement: vertical ? .stacked : .inline,
              placement: isTap ? .insideControl : .aboveControl,
              headerInset: isTap ? 28 : (vertical ? 8 : 16))
    }
    var component: FeedbackComponentLayout {
        contentLayout.component(focusEnabled: !isTap)
    }
    /// Visible Capsule bounds exclude the header's reserved width and outer whitespace.
    var capsuleFrame: CGRect {
        if isTap { return CGRect(origin: CGPoint(x: Self.outerInset, y: Self.outerInset), size: CGSize(width: contentSize.width - Self.outerInset * 2, height: contentSize.height - Self.outerInset * 2)) }
        let size = CGSize(width: railSize.width + horizontalPadding * 2,
                          height: railSize.height + verticalPadding * 2)
        return CGRect(x: interactionCenter.x - size.width / 2,
                      y: interactionCenter.y - size.height / 2,
                      width: size.width, height: size.height)
    }
    func dragDisplacement(translation: Double) -> Double {
        translation.isFinite ? translation / max(1, travelLength) : 0
    }
    init(axis: GestureAxis, stageCounts: TrackStageCounts, isTap: Bool = false) {
        self.axis = axis; self.stageCounts = stageCounts; self.isTap = isTap
    }
    init(track: TrackInteractionPresentation) {
        self.init(axis: track.axis, stageCounts: .init(stages: track.stages), isTap: track.isTap)
    }
}
