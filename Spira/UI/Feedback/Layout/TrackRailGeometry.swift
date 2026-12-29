import Foundation

/// Pixel geometry only; translating a drag never applies speed or activation policy.
enum TrackRailGeometry {
    static let inset: CGFloat = 24
    // The continuous cap needs only its radius; Stage reserves room for glyph slots.
    static let continuousInset: CGFloat = 12
    static let breadth: CGFloat = 48
    static let minimumStageExtent: CGFloat = 432
    static let stageSlotSize: CGFloat = 32
    static let neutralMarkerSize: CGFloat = 10
    static let minimumNeutralHalfExtent: CGFloat = 44
    static let neutralGap: CGFloat = 16
    static let slotGap: CGFloat = 12

    struct StageMetrics {
        let extent: CGFloat
        var neutralHalfExtent: CGFloat {
            max(minimumNeutralHalfExtent, CGFloat(GestureBinding.stageCancelDistance) * (extent - inset * 2))
        }
        var firstSlotDistance: CGFloat { neutralHalfExtent + neutralGap + stageSlotSize / 2 }
        var lastSlotDistance: CGFloat { extent / 2 - inset }
    }
    static func stageExtent(maxStagesPerSide: Int) -> CGFloat {
        let gaps = CGFloat(max(0, maxStagesPerSide - 1)) * (stageSlotSize + slotGap)
        let clearance = neutralGap + stageSlotSize / 2
        let cancel = CGFloat(GestureBinding.stageCancelDistance)
        let fixedMinimum = 2 * (minimumNeutralHalfExtent + clearance + gaps + inset)
        let proportionalMinimum = (gaps + clearance + inset * (1 - 2 * cancel)) / (0.5 - cancel)
        return ceil(max(minimumStageExtent, fixedMinimum, proportionalMinimum))
    }

    /// A render pass resolves all slots once. Icons and the selected marker read the same result.
    struct StageLayout {
        let center: CGPoint
        let metrics: StageMetrics
        let slots: [Int: CGPoint]
        init(stages: [TrackStagePresentation], in size: CGSize, axis: GestureAxis) {
            center = CGPoint(x: size.width / 2, y: size.height / 2)
            let extent = axis == .horizontal ? size.width : size.height
            metrics = StageMetrics(extent: extent)
            var negative: [Int] = [], positive: [Int] = []
            for stage in stages {
                if stage.id < 0 { negative.append(stage.id) }
                else if stage.id > 0 { positive.append(stage.id) }
            }
            negative.sort(by: >); positive.sort()
            var result: [Int: CGPoint] = [:]
            if extent > 0 {
                for side in [negative, positive] {
                    for (index, id) in side.enumerated() {
                        let fraction = side.count == 1 ? 0.5 : CGFloat(index) / CGFloat(side.count - 1)
                        let distance = metrics.firstSlotDistance + (metrics.lastSlotDistance - metrics.firstSlotDistance) * fraction
                        result[id] = TrackRailGeometry.point(0.5 + (id < 0 ? -distance : distance) / extent,
                                                            in: size, axis: axis, inset: 0)
                    }
                }
            }
            slots = result
        }
        func point(for id: Int) -> CGPoint { slots[id] ?? center }
    }
    static func point(_ position: Double, in size: CGSize, axis: GestureAxis, inset: CGFloat = Self.inset) -> CGPoint {
        let value = position.isFinite ? min(1, max(0, position)) : 0.5
        let screen = axis.screenCoordinate(value)
        return CGPoint(x: axis == .vertical ? size.width / 2 : inset + (size.width - inset * 2) * screen,
                       y: axis == .vertical ? inset + (size.height - inset * 2) * screen : size.height / 2)
    }
}
