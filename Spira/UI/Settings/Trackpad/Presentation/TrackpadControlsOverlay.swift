import SwiftUI

struct TrackpadControlsOverlay: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.trackpadReduceMotionOverride) private var reduceMotionOverride
    let snapshot: TrackpadPresentationSnapshot
    let projection: TrackpadProjection
    let choose: (TrackpadSelection) -> Void
    var selectDialAction: (String?) -> Void = { _ in }

    var body: some View {
        let contents = snapshot.labelContents(for: projection.zones)
        ZStack {
            if let center = projection.controls["dial"] {
                if snapshot.isDialSelected {
                    // The floating panel must leave with the selection before the canvas repositions.
                    TrackpadDialPreview(actions: snapshot.dialActions, selectAction: selectDialAction)
                        .position(center)
                        .transition(.identity)
                } else {
                    Button { choose(.dial) } label: {
                        TrackpadSelectionDot(isEnabled: snapshot.isDialEnabled)
                    }
                    .buttonStyle(.plain)
                    .help(Text(L10n.Settings.configureDial))
                    .accessibilityLabel(L10n.Settings.configureDial)
                    .position(center)
                    .transition(.opacity.combined(with: .scale(scale: 0.35)))
                }
            }
            ForEach(projection.zones) { zone in
                if let center = projection.labels[zone.id],
                   let content = contents[zone.id],
                   let layout = TrackpadZoneLabelLayout(corners: projection.zoneCorners[zone.id] ?? [],
                        axis: projection.geometry?.axis ?? .horizontal) {
                    TrackpadZoneLabel(content: content, axis: layout.axis)
                        .foregroundStyle(content.tone == .trigger ? SpiraColors.onTrackpadTrigger : SpiraColors.onTrackpadBand)
                        .frame(width: layout.size.width, height: layout.size.height)
                        .opacity(projection.expansion).position(center).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            ForEach(snapshot.gestures.filter { $0.startRegion != .center }) { binding in
                if let anchor = projection.controls[binding.id], snapshot.selection?.id != binding.id {
                    Button { choose(.edge(binding.id)) } label: {
                        TrackpadSelectionDot(isEnabled: binding.isEnabled)
                            .transition(.opacity)
                    }
                    .animation((reduceMotionOverride ?? reduceMotion) ? nil : .easeInOut(duration: 0.24), value: snapshot.selection?.id)
                    .buttonStyle(.plain)
                    .help(binding.isEnabled ? Text(binding.startRegion.title) : Text(L10n.Settings.disabledName(String(localized: binding.startRegion.title))))
                    .accessibilityLabel(Text(binding.startRegion.title))
                    .position(anchor)
                }
            }
        }
        .animation((reduceMotionOverride ?? reduceMotion) ? nil : .spring(response: RingMotion.springResponse, dampingFraction: RingMotion.springDamping), value: snapshot.isDialSelected)
    }
}

/// One appearance and hit footprint for the edge and center selection controls.
private struct TrackpadSelectionDot: View {
    let isEnabled: Bool

    var body: some View {
        Image(systemName: "circle.fill").font(.system(size: 8))
            .foregroundStyle(SpiraColors.trackpadRim.opacity(0.8))
            .frame(width: 34, height: 34)
            .background {
                Circle().fill(SpiraColors.trackpadEdgeControl)
                    .overlay {
                        Circle().strokeBorder(LinearGradient(colors: [
                            SpiraColors.trackpadRim.opacity(0.8),
                            SpiraColors.trackpadRim.opacity(0.15),
                            SpiraColors.trackpadRim.opacity(0.45)
                        ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                    }
            }
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.55)
            .accessibilityHidden(true)
    }
}

/// Content adapts as a group, rather than shrinking individual text or icons.
private struct TrackpadZoneLabel: View {
    let content: TrackpadZoneLabelContent
    let axis: GestureAxis

    var body: some View {
        ViewThatFits {
            if axis == .horizontal {
                HStack(spacing: TrackpadZoneLabelLayout.spacing) { icon; value }
                    .fixedSize()
            } else {
                VStack(spacing: TrackpadZoneLabelLayout.spacing) { icon; value }
                    .fixedSize()
            }
            icon.fixedSize()
        }
        .font(.system(size: TrackpadZoneLabelLayout.fontSize, weight: .semibold))
        .lineLimit(1)
    }

    private var icon: some View {
        SpiraIcon(content.icon, size: TrackpadZoneLabelLayout.iconSize)
    }
    @ViewBuilder private var value: some View {
        switch content.value {
        case .requestedTier(let tier): Text(ShuttleCommand.requestedTierResource(tier))
        case .ordinal(let index): Text(index, format: .number)
        case nil: EmptyView()
        }
    }
}
