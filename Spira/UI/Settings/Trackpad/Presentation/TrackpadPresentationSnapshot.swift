import Foundation
import SpiraExtensionKit

/// Selected editing feedback and the optional enabled-region overview are distinct layers.
/// Normal editing shows selected feedback; testing explicitly requests the overview.
enum TrackpadRegionVisibility: Equatable {
    case selectedOnly, allEnabled

    static let defaultValue = TrackpadRegionVisibility.selectedOnly

    init(showRegions: Bool) {
        self = showRegions ? .allEnabled : .selectedOnly
    }

    var showsUnselectedRegions: Bool { self == .allEnabled }
}

enum TrackpadContactStyle: Equatable { case subtle, illustration }

enum TrackpadSelection: Equatable { case edge(String), dial }

/// Ephemeral editor selection. Direction is part of identity, not stored configuration.
struct GestureStageSelection: Hashable {
    let index: Int
    let negative: Bool
    var signedIndex: Int { (negative ? -1 : 1) * (index + 1) }

    init(index: Int, negative: Bool) {
        self.index = index
        self.negative = negative
    }
    init?(signedIndex: Int) {
        guard signedIndex != 0, signedIndex != Int.min else { return nil }
        self.init(index: abs(signedIndex) - 1, negative: signedIndex < 0)
    }
}

struct TrackpadPresentationSnapshot: Equatable {
    let gestures: [GestureBinding]
    var selection: GestureBinding?
    var stage: GestureStageSelection?
    let dialActions: [SpiraAction]
    var isDialSelected: Bool
    var isDialEnabled: Bool
    var debug: TrackpadObservationSnapshot? = nil
    var regionVisibility = TrackpadRegionVisibility.defaultValue
    var showStages = true
    var actions: [SpiraAction] = []
    var contactStyle: TrackpadContactStyle = .subtle
    var contactConfirmed = false
    var confirmationOpacity = 0.4

    /// The editor may already show new values while the owning contact still uses its admitted configuration.
    var contactSelection: GestureBinding? {
        guard let captured = debug?.binding, captured.id == selection?.id,
              (debug?.hasLiveContact ?? !(debug?.fingers.isEmpty ?? true)) else { return selection }
        return captured
    }
    func resolvedForDisplay(diagnostic: TrackpadObservationSnapshot?, showContacts: Bool,
                            showRegions: Bool, showStages: Bool) -> Self {
        var value = self
        value.regionVisibility = TrackpadRegionVisibility(showRegions: showRegions)
        value.showStages = showStages
        if let diagnostic {
            value.debug = diagnostic
            if value.debug?.hasLiveContact == nil { value.debug?.hasLiveContact = !diagnostic.fingers.isEmpty }
            if selection?.id == diagnostic.binding?.id {
                value.stage = GestureStageSelection(signedIndex: diagnostic.signedStage)
            }
        }
        // Filter after resolving either live/frozen diagnostics or a preview snapshot.
        if !showContacts { value.debug?.fingers = [] }
        return value
    }
}

struct TrackpadProjection: Equatable {
    var geometry: TrackpadSurfaceGeometry?
    var surfaceCorners: [CGPoint] = []
    var zones: [TrackpadSurfaceGeometry.Zone] = []
    var expansion = 1.0
    var controls: [String: CGPoint] = [:]
    var labels: [String: CGPoint] = [:]
    /// Projected geometry only; label sizing belongs to the UI layout below.
    var zoneCorners: [String: [CGPoint]] = [:]
}

/// Screen-space label metrics, independent of camera tuning and gesture geometry.
/// Text remains upright at one readable size; vertical bands stack their content.
struct TrackpadZoneLabelLayout: Equatable {
    static let fontSize: CGFloat = 11
    static let iconSize: CGFloat = 11
    static let spacing: CGFloat = 3
    let size: CGSize
    let axis: GestureAxis

    init?(corners: [CGPoint], axis: GestureAxis) {
        guard corners.count == 4, corners.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        let width = corners.map(\.x).max()! - corners.map(\.x).min()!
        let height = corners.map(\.y).max()! - corners.map(\.y).min()!
        let availableWidth = max(0, width - 8)
        let availableHeight = max(0, height - 8)
        let labelWidth = axis == .horizontal ? availableWidth : min(64, availableWidth)
        let labelHeight = min(axis == .horizontal ? 18 : 34, availableHeight)
        guard labelWidth >= Self.iconSize, labelHeight >= Self.iconSize else { return nil }
        size = CGSize(width: labelWidth, height: labelHeight)
        self.axis = axis
    }
}

/// The overlay receives ready-to-render content, without interpreting Action bindings.
struct TrackpadZoneLabelContent: Equatable {
    enum Value: Equatable { case ordinal(Int), requestedTier(Int) }
    enum Tone: Equatable { case band, trigger }
    let icon: ExtensionIcon
    let value: Value?
    let tone: Tone

    init(zone: TrackpadSurfaceGeometry.Zone, action: SpiraAction?) {
        switch zone.title {
        case .cancel:
            icon = .systemSymbol("xmark"); value = nil; tone = .trigger
        case .shuttle(let tier):
            icon = action?.icon ?? .systemSymbol("keyboard"); value = tier.map { .requestedTier($0) }; tone = .trigger
        case .continuous:
            icon = action?.icon ?? .systemSymbol("slider.horizontal.3"); value = nil; tone = .trigger
        case .stage(_, let index), .tap(let index):
            icon = action?.icon ?? .systemSymbol("rectangle"); tone = .band
            value = .ordinal(index)
        }
    }
}

extension TrackpadPresentationSnapshot {
    func labelContents(for zones: [TrackpadSurfaceGeometry.Zone]) -> [String: TrackpadZoneLabelContent] {
        let binding = contactSelection
        let lookup = Dictionary(actions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return Dictionary(zones.map { zone in
            let id: String?
            switch zone.title {
            case .cancel: id = nil
            case .shuttle(let tier):
                if case .shuttle(let control) = binding?.resolvedSnapshot?.interaction.operation {
                    id = (tier ?? 0) < 0 ? control.reverseActionID : (tier ?? 0) > 0 ? control.forwardActionID : control.stopActionID
                } else { id = nil }
            case .continuous: id = binding?.continuousActionID
            case .stage(let direction, let index):
                let ids = direction.isNegative ? binding?.negativeActionIDs : binding?.positiveActionIDs
                id = ids?.indices.contains(index - 1) == true ? ids?[index - 1] : nil
            case .tap(let index):
                let taps = binding?.triggerConfiguration.tapZones ?? []
                id = taps.indices.contains(index - 1) ? taps[index - 1].actionID : binding?.triggerConfiguration.tapActionID
            }
            let action: SpiraAction?
            if case .shuttle = zone.title, let captured = debug?.requestedAction, captured.id == id,
               case .keyboardShortcut = captured.configuration {
                action = captured
            } else { action = id.flatMap { lookup[$0] } }
            return (zone.id, TrackpadZoneLabelContent(zone: zone, action: action))
        }, uniquingKeysWith: { first, _ in first })
    }
}
