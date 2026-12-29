import Foundation
import SpiraExtensionKit

/// Alpha profiles follow movement coordinates; texture rows do not affect their direction.
enum TrackpadBandFill: Hashable {
    case solid, fadeNegative, fadePositive, continuous, backdrop

    func opacity(at coordinate: Double) -> Double {
        let coordinate = min(1, max(0, coordinate))
        let outward: Double
        switch self {
        case .solid: return 1
        case .fadeNegative: outward = 1 - coordinate
        case .fadePositive: outward = coordinate
        case .continuous, .backdrop: outward = abs(coordinate * 2 - 1)
        }
        let progress = min(1, max(0, (outward - 0.15) / 0.85))
        return 1 - progress * progress * (3 - 2 * progress)
    }
}

struct TrackpadSurfaceGeometry: Equatable {
    struct Zone: Identifiable, Equatable {
        enum Title: Equatable { case tap(Int), cancel, stage(GestureDirection, Int), continuous(GestureAxis), shuttle(Int?) }
        let id: String
        let rect: CGRect
        let title: Title
        let highlighted: Bool
        var fill = TrackpadBandFill.solid
        var intensity = 1.0
        var labelAnchor: CGPoint?
        var ordinal: Int? {
            switch title { case .stage(_, let index), .tap(let index): index; default: nil }
        }
        var stageSelection: GestureStageSelection? = nil
        var center: CGPoint { labelAnchor ?? CGPoint(x: rect.midX, y: rect.midY) }
    }
    struct Layer: Equatable {
        enum ColorRole: Equatable { case stage, selected, activation, inactive }
        let rect: CGRect
        let color: ColorRole
        let fill: TrackpadBandFill
        let intensity: Double
    }
    struct TriggerFeedback: Equatable {
        let phase: TrackpadObservationPhase
        let armingProgress: Double
        let origin: CGPoint
        let current: CGPoint?
    }
    /// Exact recognition bounds; the inset glass capsule is presentation only.
    var activationBounds: CGRect?
    var triggerZones: [CGRect] = []
    var triggerFeedback: TriggerFeedback?
    var layers: [Layer] = []
    var inactiveLayers: [Layer] = []
    var anchors: [String: CGPoint] = ["dial": CGPoint(x: 0.5, y: 0.5)]
    var allRegions: [CGRect] = []
    var selectedRegion: CGRect?
    var zones: [Zone] = []
    var axis = GestureAxis.horizontal
    var isContinuous = false
    private var edgeGapMeters = 0.0005

    init(snapshot: TrackpadPresentationSnapshot, tuning: TrackpadPresentationTuning = .standard) {
        edgeGapMeters = max(0, min(3, tuning.edgeInsetMillimeters)) / 1000
        for binding in snapshot.gestures where binding.startRegion != .center {
            let band = Self.edgeBandRect(binding.startRect, edge: binding.startRegion, insetMillimeters: tuning.edgeInsetMillimeters)
            anchors[binding.id] = CGPoint(x: band.midX, y: band.midY)
        }
        if snapshot.regionVisibility.showsUnselectedRegions {
            allRegions = snapshot.gestures.filter { $0.isEnabled && $0.id != snapshot.selection?.id }.map { CGRect(x: $0.activationRect.x, y: $0.activationRect.y, width: $0.activationRect.width, height: $0.activationRect.height) }
        }
        inactiveLayers = allRegions.map { rect in
            Layer(rect: rect, color: .inactive, fill: .solid, intensity: 1)
        }
        guard let binding = snapshot.contactSelection else { return }
        axis = binding.axis
        isContinuous = binding.resolvedSnapshot?.isScalarInteraction == true
        let r = Self.edgeBandRect(binding.startRect, edge: binding.startRegion, insetMillimeters: tuning.edgeInsetMillimeters)
        let trigger = binding.resolvedTrigger
        let active = Self.edgeBandRect(trigger.activationRect, edge: binding.startRegion, insetMillimeters: tuning.edgeInsetMillimeters)
        let exact = trigger.activationRect
        activationBounds = CGRect(x: exact.x, y: exact.y, width: exact.width, height: exact.height)
        if binding.triggerConfiguration.activation == .tap, let tapZones = binding.triggerConfiguration.tapZones {
            triggerZones = tapZones.compactMap { zone in
                let lower = max(binding.axis == .horizontal ? exact.x : exact.y, zone.lower)
                let upper = min(binding.axis == .horizontal ? exact.x + exact.width : exact.y + exact.height, zone.upper)
                guard upper > lower else { return nil }
                return binding.axis == .horizontal
                    ? CGRect(x: lower, y: exact.y, width: upper - lower, height: exact.height)
                    : CGRect(x: exact.x, y: lower, width: exact.width, height: upper - lower)
            }
        }
        if binding.triggerConfiguration.activation == .tap {
            for (index, rect) in triggerZones.enumerated() {
                zones.append(.init(id: "tap-\(index)", rect: rect, title: .tap(index + 1), highlighted: false))
            }
        }
        let debug = snapshot.debug?.binding?.id == binding.id ? snapshot.debug : nil
        let start = trigger.origin(contact: debug?.start)
        if let debug {
            triggerFeedback = .init(phase: debug.phase, armingProgress: min(1, max(0, debug.armingProgress)),
                                    origin: binding.triggerConfiguration.activation == .tap ? (debug.start ?? start) : start, current: debug.current)
        }
        selectedRegion = active
        anchors[binding.id] = CGPoint(x: active.midX, y: active.midY)
        if !snapshot.showStages || binding.triggerConfiguration.activation == .tap { buildLayers(); return }
        let horizontal = binding.axis == .horizontal
        let coordinate = horizontal ? start.x : start.y
        func rect(_ lower: Double, _ upper: Double) -> CGRect {
            horizontal ? CGRect(x: lower, y: r.minY, width: max(0, upper - lower), height: r.height)
                : CGRect(x: r.minX, y: lower, width: r.width, height: max(0, upper - lower))
        }
        if binding.usesStageLayout {
            let neutral = GestureStageLayout(binding: binding).neutralDistance
            zones.append(.init(id: "cancel", rect: rect(max(0, coordinate - neutral), min(1, coordinate + neutral)),
                               title: .cancel, highlighted: debug?.signedStage == 0))
            let layout = GestureStageLayout(binding: binding)
            for stage in layout.stages {
                let negative = stage.signedIndex < 0
                let index = abs(stage.signedIndex) - 1
                let nearCoordinate = coordinate + (negative ? -stage.near : stage.near)
                let farCoordinate = coordinate + (negative ? -stage.far : stage.far)
                let title: Zone.Title
                let identity: String
                switch stage.content {
                case .request(let index, _):
                    title = .shuttle(index); identity = "request-\(index)"
                case .action:
                    title = .stage(negative ? .negative : .positive, index + 1)
                    identity = "\(negative)-\(index)"
                }
                zones.append(.init(id: identity, rect: rect(min(nearCoordinate, farCoordinate), max(nearCoordinate, farCoordinate)),
                    title: title, highlighted: debug.map { $0.signedStage == stage.signedIndex } ?? (snapshot.stage?.signedIndex == stage.signedIndex),
                    fill: index == binding.stageCount - 1 ? (negative ? .fadeNegative : .fadePositive) : .solid,
                    intensity: pow(0.78, Double(index)), stageSelection: binding.stageCount > 0 ? .init(index: index, negative: negative) : nil))
            }
        } else {
            let lo = max(0, coordinate - binding.fullRangeDistance), hi = min(1, coordinate + binding.fullRangeDistance)
            let title: Zone.Title
            if case .shuttle = binding.resolvedSnapshot?.resolved.behavior { title = .shuttle(debug?.requestedStage) }
            else { title = .continuous(binding.axis) }
            zones.append(.init(id: "continuous", rect: rect(lo, hi), title: title, highlighted: false, fill: .continuous,
                               labelAnchor: selectedRegion.map { CGPoint(x: $0.midX, y: $0.midY) }))
        }
        buildLayers()
    }
    /// Edge placement preserves the configured depth. The gap is a presentation style only.
    static func edgeBandRect(_ rect: NormalizedRect, edge: GestureStartRegion, insetMillimeters: Double = 0.5) -> CGRect {
        var band = CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
        let surface = TrackpadSurfaceCalibration.magicTrackpad
        let gap = max(0, min(3, insetMillimeters)) / 1000
        switch edge {
        case .left, .right:
            let inset = gap / Double(surface.width)
            band.size.width = min(band.width, 1 - inset * 2)
            band.origin.x = edge == .left ? inset : 1 - inset - band.width
        case .top, .bottom:
            let inset = gap / Double(surface.depth)
            band.size.height = min(band.height, 1 - inset * 2)
            band.origin.y = edge == .bottom ? inset : 1 - inset - band.height
        case .center: break
        }
        return band
    }

    var bandBounds: CGRect? {
        guard let selectedRegion else { return nil }
        var bounds = zones.reduce(selectedRegion) { $0.union($1.rect) }
        let surface = TrackpadSurfaceCalibration.magicTrackpad
        let transverse = axis == .horizontal ? bounds.height * Double(surface.depth) : bounds.width * Double(surface.width)
        let endGap = edgeGapMeters + max(0, TrackpadSurfaceCalibration.glassCornerRadius - transverse / 2)
        if axis == .horizontal {
            let inset = endGap / Double(surface.width)
            let lo = max(bounds.minX, inset), hi = min(bounds.maxX, 1 - inset)
            bounds.origin.x = lo
            bounds.size.width = max(0, hi - lo)
        } else {
            let inset = endGap / Double(surface.depth)
            let lo = max(bounds.minY, inset), hi = min(bounds.maxY, 1 - inset)
            bounds.origin.y = lo
            bounds.size.height = max(0, hi - lo)
        }
        return bounds
    }

    private mutating func buildLayers() {
        guard let selectedRegion, let bounds = bandBounds else { return }
        // Both modes share one translucent capsule; zones remain available for labels.
        layers.append(.init(rect: bounds, color: .stage, fill: .solid, intensity: 1))
        layers.append(.init(rect: selectedRegion,
                            color: .activation, fill: .solid, intensity: 1))
    }

    static func center(_ rect: NormalizedRect) -> CGPoint {
        CGPoint(x: rect.x + rect.width / 2, y: rect.y + rect.height / 2)
    }
}
