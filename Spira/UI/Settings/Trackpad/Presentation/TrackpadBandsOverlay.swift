import SwiftUI
import SpiraExtensionKit

/// Native SwiftUI shapes and gradients; RealityKit supplies only the surface projection.
struct TrackpadBandsOverlay: View {
    let projection: TrackpadProjection
    var highlightedZoneID: String? = nil
    var highlightOpacity = 0.0

    var body: some View {
        if let geometry = projection.geometry {
            TrackpadProjectedSurface(projection: projection) {
                TrackpadBandsView(geometry: geometry, reveal: projection.expansion,
                    highlightedZoneID: highlightedZoneID, highlightOpacity: highlightOpacity)
            }
        }
    }
}

/// Shared plane for native decorations that must follow the model's camera and drag pose.
struct TrackpadProjectedSurface<Content: View>: View {
    let projection: TrackpadProjection
    @ViewBuilder var content: () -> Content
    var body: some View {
        let calibration = TrackpadSurfaceCalibration.magicTrackpad
        let size = CGSize(width: 1000, height: 1000 * CGFloat(calibration.depth / calibration.width))
        if let matrix = TrackpadSurfaceProjection.transform(size: size, corners: projection.surfaceCorners) {
            content()
                .frame(width: size.width, height: size.height)
                .projectionEffect(ProjectionTransform(matrix))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

/// Edit the dark glass band and translucent white trigger here. All frames come from the shared normalized geometry.
struct TrackpadBandsView: View {
    let geometry: TrackpadSurfaceGeometry
    var reveal = 1.0
    var highlightedZoneID: String? = nil
    var highlightOpacity = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let triggerPadding: CGFloat = 6
    private let highlightWidth: CGFloat = 1.2

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                ForEach(geometry.inactiveLayers.indices, id: \.self) { index in
                    layer(geometry.inactiveLayers[index], in: proxy.size)
                }
                ZStack(alignment: .topLeading) {
                    ForEach(geometry.layers.indices, id: \.self) { index in
                        layer(geometry.layers[index], in: proxy.size)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                .mask {
                    if let bounds = geometry.bandBounds {
                        Capsule().frame(width: bounds.width * proxy.size.width, height: bounds.height * proxy.size.height)
                            .position(position(bounds, in: proxy.size))
                    }
                }
                .opacity(reveal)
                if let zone = geometry.zones.first(where: { $0.id == highlightedZoneID }) {
                    let diameter = min(zone.rect.width * proxy.size.width, zone.rect.height * proxy.size.height) * 0.85
                    Circle().fill(RadialGradient(colors: [SpiraColors.trackpadRim.opacity(0.65), SpiraColors.trackpadRim.opacity(0.18), .clear],
                        center: .center, startRadius: 0, endRadius: max(1, diameter / 2)))
                        .overlay { Circle().strokeBorder(SpiraColors.trackpadRim.opacity(0.45), lineWidth: 0.8) }
                        .frame(width: diameter, height: diameter)
                        .scaleEffect(1.3 - highlightOpacity * 0.3)
                        .position(position(zone.rect, in: proxy.size)).opacity(highlightOpacity * reveal)
                }
                triggerFeedback(in: proxy.size)
                    .opacity(reveal)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: geometry.triggerFeedback?.phase)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: proxy.size.width * TrackpadSurfaceCalibration.glassCornerRadius / Double(TrackpadSurfaceCalibration.magicTrackpad.width)))
        }
        // The illustration is white glass in both app appearances.
        .environment(\.colorScheme, .dark)
    }

    /// Feedback uses recognition bounds and contact coordinates, independently of the glass styling.
    @ViewBuilder private func triggerFeedback(in size: CGSize) -> some View {
        ForEach(geometry.triggerZones.indices, id: \.self) { index in
            let zone = geometry.triggerZones[index]
            let selected = geometry.triggerFeedback.map { zone.contains($0.origin) } ?? false
            Rectangle().fill(feedbackColor.opacity(selected ? 0.2 : 0.04))
                .overlay { Rectangle().strokeBorder(feedbackColor.opacity(0.3), lineWidth: 1) }
                .frame(width: zone.width * size.width, height: zone.height * size.height)
                .position(position(zone, in: size))
        }
        if let feedback = geometry.triggerFeedback, feedback.phase != .idle && feedback.phase != .active {
            let origin = point(feedback.origin, in: size)
            Circle().fill(feedbackColor.opacity(0.2))
                .frame(width: 22, height: 22).position(origin)
            Circle().strokeBorder(feedbackColor.opacity(0.4), lineWidth: 1)
                .frame(width: 22, height: 22).position(origin)
            if feedback.phase == .waiting || feedback.phase == .recognizing {
                Circle().trim(from: 0, to: feedback.armingProgress)
                    .stroke(feedbackColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 22, height: 22).position(origin)
                    .animation(reduceMotion ? nil : .linear(duration: 0.08), value: feedback.armingProgress)
            } else {
                Image(systemName: feedback.phase == .committed ? "checkmark" : feedback.phase == .cancelled ? "xmark" : "circle.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(feedbackColor)
                    .position(origin)
            }
        }
    }

    private var feedbackColor: Color {
        switch geometry.triggerFeedback?.phase {
        case .cancelled: return SpiraColors.onTrackpadBand
        case .idle, nil: return SpiraColors.onTrackpadTrigger
        default: return SpiraColors.trackpadTouch
        }
    }

    private func point(_ point: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: point.x * size.width, y: (1 - point.y) * size.height)
    }

    @ViewBuilder private func layer(_ layer: TrackpadSurfaceGeometry.Layer, in size: CGSize) -> some View {
        let rect = layer.rect
        let scale = size.width / 1000
        let padding = layer.color == .activation
            ? min(triggerPadding * scale, min(rect.width * size.width, rect.height * size.height) * 0.2) : 0
        Group {
            switch layer.color {
            case .activation:
                Capsule().fill(SpiraColors.trackpadRegion)
                    .overlay {
                        Capsule().strokeBorder(SpiraColors.trackpadBandHighlight.opacity(0.3), lineWidth: 0.8 * scale)
                    }
            case .inactive:
                Capsule().fill(SpiraColors.trackpadBandGlass.opacity(0.3))
            case .stage, .selected:
                glassCapsule(scale: scale)
            }
        }
        .frame(width: max(0, rect.width * size.width - padding * 2),
               height: max(0, rect.height * size.height - padding * 2))
        .position(position(rect, in: size))
    }

    private func glassCapsule(scale: CGFloat) -> some View {
        Capsule().fill(LinearGradient(stops: [
            .init(color: SpiraColors.trackpadBandGlassTop, location: 0),
            .init(color: SpiraColors.trackpadBandGlass, location: 0.55),
            .init(color: SpiraColors.trackpadBandGlassBottom, location: 1)
        ], startPoint: .top, endPoint: .bottom))
            .overlay {
                Capsule().strokeBorder(LinearGradient(stops: [
                    .init(color: SpiraColors.trackpadBandHighlight, location: 0),
                    .init(color: SpiraColors.trackpadBandHighlight.opacity(0.12), location: 0.45),
                    .init(color: SpiraColors.trackpadBandHighlight.opacity(0.55), location: 0.8),
                    .init(color: SpiraColors.trackpadBandHighlight.opacity(0.18), location: 1)
                ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: highlightWidth * scale)
            }
    }

    private func position(_ rect: CGRect, in size: CGSize) -> CGPoint {
        CGPoint(x: rect.midX * size.width, y: (1 - rect.midY) * size.height)
    }


}

/// Hit regions use the same flat-to-model transform and rectangles as the visible bands.
struct TrackpadZoneInteractionOverlay: View {
    let projection: TrackpadProjection
    let choose: (TrackpadSurfaceGeometry.Zone) -> Void
    var body: some View {
        let surface = TrackpadSurfaceCalibration.magicTrackpad
        let size = CGSize(width: 1000, height: 1000 * CGFloat(surface.depth / surface.width))
        if let matrix = TrackpadSurfaceProjection.transform(size: size, corners: projection.surfaceCorners) {
            ZStack(alignment: .topLeading) {
                ForEach(projection.zones.filter { zone in
                    if case .cancel = zone.title { return false }; return true
                }) { zone in
                    Button { choose(zone) } label: {
                        Color.clear.frame(width: zone.rect.width * size.width, height: zone.rect.height * size.height)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(projection.expansion < 0.5)
                        .accessibilityLabel { _ in zoneLabel(zone) }
                        .position(x: zone.rect.midX * size.width, y: (1 - zone.rect.midY) * size.height)
                }
            }.frame(width: size.width, height: size.height)
                .projectionEffect(ProjectionTransform(matrix))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
    @ViewBuilder private func zoneLabel(_ zone: TrackpadSurfaceGeometry.Zone) -> some View {
        let label = zone.ordinal.map { Text(L10n.Settings.zoneNumber($0)) } ?? Text(L10n.Settings.control)
        switch zone.title {
        case .stage(let direction, _):
            HStack {
                label
                if let axis = projection.geometry?.axis { Text(axis.directionTitle(direction)) }
            }
        default: label
        }
    }
}

#if DEBUG
#Preview("Bands · SwiftUI · Light") {
    let bindings = SpiraConfiguration.demo.defaultProfile.gestureBindings
    TrackpadBandsView(geometry: .init(snapshot: .init(gestures: bindings, selection: bindings.first,
        stage: .init(index: 1, negative: false), dialActions: [], isDialSelected: false, isDialEnabled: true)))
        .frame(width: 700, height: 500).padding(20)
        .background(SpiraColors.surface).preferredColorScheme(.light)
}
#Preview("Bands · SwiftUI · Dark") {
    let bindings = SpiraConfiguration.demo.defaultProfile.gestureBindings
    TrackpadBandsView(geometry: .init(snapshot: .init(gestures: bindings, selection: bindings.last,
        stage: nil, dialActions: [], isDialSelected: false, isDialEnabled: true)))
        .frame(width: 700, height: 500).padding(20)
        .background(SpiraColors.surface).preferredColorScheme(.dark)
}
/// Flat, memory-only composition of the same band and button overlays used by the app.
private struct TrackpadBandsControlsPreview: View {
    @State private var selectedID: String? = SpiraConfiguration.demo.defaultProfile.gestureBindings.first?.id
    @State private var dialSelected = false
    @State private var stage: GestureStageSelection? = .init(index: 1, negative: false)
    @State private var highlightedZoneID: String?
    @State private var highlightToken: UUID?
    @State private var highlightVisible = false
    private let bindings = SpiraConfiguration.demo.defaultProfile.gestureBindings
    private let size = CGSize(width: 700, height: 500)

    init(edge: GestureStartRegion = .top) {
        _selectedID = State(initialValue: SpiraConfiguration.demo.defaultProfile.gestureBindings.first { $0.startRegion == edge }?.id)
    }

    private var snapshot: TrackpadPresentationSnapshot {
        .init(gestures: bindings, selection: bindings.first { $0.id == selectedID }, stage: stage,
              dialActions: [], isDialSelected: dialSelected, isDialEnabled: true, actions: SpiraConfiguration.demo.actions)
    }
    private var projection: TrackpadProjection {
        let geometry = TrackpadSurfaceGeometry(snapshot: snapshot)
        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * size.width, y: (1 - p.y) * size.height) }
        var value = TrackpadProjection()
        value.geometry = geometry
        value.surfaceCorners = [.zero, CGPoint(x: size.width, y: 0), CGPoint(x: size.width, y: size.height), CGPoint(x: 0, y: size.height)]
        value.zones = geometry.zones
        value.controls = geometry.anchors.mapValues(point)
        for zone in geometry.zones {
            value.labels[zone.id] = point(zone.center)
            value.zoneCorners[zone.id] = [
                CGPoint(x: zone.rect.minX, y: zone.rect.maxY), CGPoint(x: zone.rect.maxX, y: zone.rect.maxY),
                CGPoint(x: zone.rect.maxX, y: zone.rect.minY), CGPoint(x: zone.rect.minX, y: zone.rect.minY)
            ].map(point)
        }
        return value
    }

    var body: some View {
        ZStack {
            TrackpadBandsView(geometry: TrackpadSurfaceGeometry(snapshot: snapshot), highlightedZoneID: highlightedZoneID, highlightOpacity: highlightVisible ? 1 : 0)
                .allowsHitTesting(false)
            TrackpadZoneInteractionOverlay(projection: projection) { zone in
                highlightedZoneID = zone.id; highlightVisible = true; highlightToken = UUID()
                if let selection = zone.stageSelection { stage = selection }
            }
            TrackpadControlsOverlay(snapshot: snapshot, projection: projection) { choice in
                switch choice {
                case .edge(let id): selectedID = id; dialSelected = false
                case .dial: selectedID = nil; dialSelected = true
                }
            }
            .environment(\.colorScheme, .dark)
        }
        .frame(width: size.width, height: size.height)
        .task(id: highlightToken) {
            guard highlightToken != nil else { return }
            do { try await Task.sleep(for: .milliseconds(280)) } catch { return }
            withAnimation(.easeOut(duration: 0.32)) { highlightVisible = false }
        }
        .background(Color.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 30))
        .padding(20).background(SpiraColors.canvas)
    }
}

#Preview("Bands & Cancel Control · Light") {
    TrackpadBandsControlsPreview().preferredColorScheme(.light)
}
#Preview("Bands & Cancel Control · Dark") {
    TrackpadBandsControlsPreview().preferredColorScheme(.dark)
}
#Preview("Labels · Horizontal") {
    TrackpadBandsControlsPreview(edge: .top)
}
#Preview("Labels · Vertical") {
    TrackpadBandsControlsPreview(edge: .right)
}
/// Each panel uses the production renderer with synthetic, memory-only recognition snapshots.
private struct WholeEdgeTriggerPreview: View {
    private let phases: [TrackpadObservationPhase] = [.waiting, .recognizing, .active, .committed, .cancelled]
    private var binding: GestureBinding {
        var value = SpiraConfiguration.demo.defaultProfile.gestureBindings.last!
        value.triggerConfiguration = .init(coverage: .wholeEdge, reference: .contact)
        return value
    }
    private func geometry(for phase: TrackpadObservationPhase) -> TrackpadSurfaceGeometry {
        let binding = binding
        var debug = TrackpadObservationSnapshot()
        debug.binding = binding
        debug.phase = phase
        debug.start = CGPoint(x: 0.25, y: 0.04)
        debug.current = CGPoint(x: phase == .waiting ? 0.25 : 0.48, y: 0.04)
        debug.armingProgress = phase == .waiting ? 0.15 : 0.65
        return .init(snapshot: .init(gestures: [binding], selection: binding, stage: nil,
            dialActions: [], isDialSelected: false, isDialEnabled: false, debug: debug))
    }
    var body: some View {
        VStack(spacing: 8) {
            ForEach(phases, id: \.rawValue) { phase in
                TrackpadBandsView(geometry: geometry(for: phase))
                    .frame(width: 650, height: 95)
                    .background(Color.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .padding().background(SpiraColors.canvas)
    }
}

#Preview("Whole Edge · Contact · Recognition States") {
    WholeEdgeTriggerPreview()
}
#endif
