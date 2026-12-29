import SwiftUI
import SpiraExtensionKit

struct GestureFeedbackRail: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let track: TrackInteractionPresentation
    var tuning: GestureFeedbackTuning = .standard
    private var vertical: Bool { track.axis == .vertical }

    var body: some View {
        let layout = TrackFeedbackLayout(track: track)
        GeometryReader { geometry in
            let stageLayout = TrackRailGeometry.StageLayout(stages: track.stages, in: geometry.size, axis: track.axis)
            let anchor = TrackRailGeometry.point(track.neutralPosition, in: geometry.size, axis: track.axis, inset: layout.railInset)
            let selected = track.stages.first { $0.id == track.selectedStage }
            let tip = track.stages.isEmpty ? TrackRailGeometry.point(track.position, in: geometry.size, axis: track.axis, inset: layout.railInset)
                : stageLayout.point(for: selected?.id ?? 0)
            ZStack {
                if track.stages.isEmpty {
                    GestureElasticPull(anchor: anchor, tip: tip, vertical: vertical,
                        waiting: false, strength: tuning.stretch)
                } else {
                    GestureStageMarker(position: tip, selected: selected != nil,
                        waiting: false, reduceMotion: reduceMotion,
                        response: tuning.stageResponse, damping: tuning.stageDamping)
                        .allowsHitTesting(false)
                    ForEach(track.stages) { stage in
                        GestureStageSlot(stage: stage, selected: stage.id == track.selectedStage,
                                         waiting: false)
                            .position(stageLayout.point(for: stage.id))
                    }
                }
            }
        }
        .frame(width: layout.railSize.width, height: layout.railSize.height)
    }
}

/// One opaque silhouette: circular caps and tangent neck curves share a single fill.
struct GestureElasticPullShape: Shape {
    let anchor: CGPoint
    var tip: CGPoint
    let vertical: Bool
    var strength: Double = 0.28

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(tip.x, tip.y) }
        set { tip = CGPoint(x: newValue.first, y: newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        let delta = vertical ? tip.y - anchor.y : tip.x - anchor.x
        let distance = abs(delta)
        let direction: CGFloat = delta >= 0 ? 1 : -1
        let transform = vertical
            ? CGAffineTransform(a: 0, b: direction, c: 1, d: 0, tx: anchor.x, ty: anchor.y)
            : CGAffineTransform(a: direction, b: 0, c: 0, d: 1, tx: anchor.x, ty: anchor.y)
        let radius: CGFloat = 12
        // One contour at every distance. Smoothstep starts with a full Capsule
        // and eases both the origin cap and neck into their stretched dimensions.
        let fraction = min(1, max(0, (distance - radius * 2) / (radius * 4)))
        let deformation = fraction * fraction * (3 - 2 * fraction)
        let originRadius = radius - deformation * 6
        let amount = CGFloat(strength.isFinite ? min(1, max(0, strength)) : 0.28)
        let neck = originRadius * (1 - amount * 0.8 * deformation)
        let middle = distance / 2
        let shoulder = 24 * distance / (distance + 96)
        var path = Path()
        path.move(to: CGPoint(x: 0, y: -originRadius))
        path.addCurve(to: CGPoint(x: middle, y: -neck),
                      control1: CGPoint(x: shoulder, y: -originRadius),
                      control2: CGPoint(x: middle - shoulder, y: -neck))
        path.addCurve(to: CGPoint(x: distance, y: -radius),
                      control1: CGPoint(x: middle + shoulder, y: -neck),
                      control2: CGPoint(x: distance - shoulder, y: -radius))
        path.addArc(center: CGPoint(x: distance, y: 0), radius: radius,
                    startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
        path.addCurve(to: CGPoint(x: middle, y: neck),
                      control1: CGPoint(x: distance - shoulder, y: radius),
                      control2: CGPoint(x: middle + shoulder, y: neck))
        path.addCurve(to: CGPoint(x: 0, y: originRadius),
                      control1: CGPoint(x: middle - shoulder, y: neck),
                      control2: CGPoint(x: shoulder, y: originRadius))
        path.addArc(center: .zero, radius: originRadius,
                    startAngle: .degrees(90), endAngle: .degrees(270), clockwise: false)
        path.closeSubpath()
        return path.applying(transform)
    }
}

private struct GestureElasticPull: View {
    let anchor: CGPoint
    let tip: CGPoint
    let vertical: Bool
    let waiting: Bool
    var strength = 0.28

    var body: some View {
        GestureElasticPullShape(anchor: anchor, tip: tip, vertical: vertical, strength: strength)
            .fill(waiting ? FloatingFeedbackStyle.pullWaiting : FloatingFeedbackStyle.pullReady)
    }
}

private struct GestureStageSlot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let stage: TrackStagePresentation
    let selected: Bool
    let waiting: Bool

    var body: some View {
        Group {
            if let action = stage.action {
                let style = FloatingFeedbackStyle.iconStyle(.resolve(enabled: action.isEnabled, waiting: waiting, selected: selected))
                SpiraIcon(action.icon, size: 16, foreground: style.foreground).opacity(style.glyphOpacity)
                    .accessibilityLabel(Text(verbatim: action.displayName))
            } else {
                Text(abs(stage.id), format: .number).font(.caption.weight(.semibold))
            }
        }
        .foregroundStyle(selected && !waiting ? FloatingFeedbackStyle.accent : FloatingFeedbackStyle.secondary)
        .frame(width: TrackRailGeometry.stageSlotSize, height: TrackRailGeometry.stageSlotSize)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: selected)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: waiting)
    }
}

#if DEBUG
#Preview("Window destination · Passive outline") {
    ZStack {
        GesturePreviewBackdrop()
        WindowDestinationOutline().frame(width: 400, height: 300)
    }.frame(width: 560, height: 400)
}
#endif
