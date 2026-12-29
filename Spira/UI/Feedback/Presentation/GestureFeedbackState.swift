import Foundation
import Observation
import SpiraExtensionKit

@MainActor @Observable final class GestureFeedbackState {
    private(set) var geometry = PreparedIconGeometry()
    var track: TrackInteractionPresentation? {
        didSet { if Self.icons(oldValue) != Self.icons(track) { geometry.prepare(Self.icons(track)) } }
    }
    private static func icons(_ track: TrackInteractionPresentation?) -> [ExtensionIcon] {
        (track?.stages.compactMap { $0.action?.icon } ?? []) + (track?.action.map { [$0.icon] } ?? [])
    }
    var detail: String?


    var controlLayout: TrackFeedbackLayout {
        track.map(TrackFeedbackLayout.init(track:)) ?? .init(axis: .horizontal, stageCounts: .none)
    }
    var contentSize: CGSize { controlLayout.contentSize }
    func plan(backdrop: FeedbackBackdropStyle = .standard) -> FeedbackPresentationPlan {
        FeedbackPresentationPlan(component: controlLayout.component, backdrop: backdrop)
    }
    var viewportSize: CGSize { plan().canvas.canvasSize }
}


extension ShuttleCommand {
    static func requestedTierResource(_ tier: Int) -> LocalizedStringResource {
        switch tier {
        case -3: L10n.System.shuttleRequestedReverse4
        case -2: L10n.System.shuttleRequestedReverse2
        case -1: L10n.System.shuttleRequestedReverse1
        case 1: L10n.System.shuttleRequestedForward1
        case 2: L10n.System.shuttleRequestedForward2
        case 3: L10n.System.shuttleRequestedForward4
        default: L10n.System.shuttleRequestedStop
        }
    }
}
