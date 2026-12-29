import Foundation
import SpiraExtensionKit

/// Compiles spatial segments independently of dispatch timing and renderer choice.
struct GestureStageLayout {
    struct Stage {
        enum Content { case action(String), request(Int, actionID: String) }
        let id: String
        let signedIndex: Int
        let near: Double
        let far: Double
        let content: Content
        var actionID: String {
            switch content { case .action(let id), .request(_, let id): id }
        }
    }
    let origin: Double
    let stages: [Stage]
    let neutralDistance: Double
    private let hysteresis: Double
    private let isLive: Bool
    init(binding: ResolvedGestureBinding) {
        origin = binding.fixedAxisOrigin
        let live = binding.interaction.update == .immediate
        isLive = live
        neutralDistance = live ? binding.neutralDistance : GestureBinding.stageCancelDistance
        hysteresis = live ? 0.035 * binding.fullRangeDistance : 0.012
        var result: [Stage] = []
        for negative in [true, false] {
            let thresholds: [Double]
            if live { thresholds = (0..<3).map { binding.neutralDistance + Double($0) * binding.fullRangeDistance / 3 } }
            else { thresholds = binding.stageThresholds(negative: negative) }
            for (index, near) in thresholds.enumerated() {
                let far = index + 1 < thresholds.count ? thresholds[index + 1]
                    : live ? neutralDistance + binding.fullRangeDistance : (negative ? origin : 1 - origin)
                let signed = (negative ? -1 : 1) * (index + 1)
                let content: Stage.Content
                switch binding.interaction.operation {
                case .staged(let selection): content = .action(negative ? selection[index].negativeActionID : selection[index].positiveActionID)
                case .shuttle(let control): content = .request(signed, actionID: negative ? control.reverseActionID : control.forwardActionID)
                case .continuous, .rotary: continue
                }
                result.append(.init(id: "stage-\(index + 1)", signedIndex: signed, near: near, far: far, content: content))
            }
        }
        stages = result
    }
    func selected(displacement: Double, previous: Int) -> Stage? {
        if isLive && abs(displacement) <= neutralDistance { return nil }
        let selected = InteractionSegmentation.selected(displacement: displacement, previous: previous,
            neutral: neutralDistance,
            negativeBoundaries: stages.filter { $0.signedIndex < 0 }.map(\.near),
            positiveBoundaries: stages.filter { $0.signedIndex > 0 }.map(\.near), hysteresis: hysteresis)
        return stages.first { $0.signedIndex == selected }
    }
}
