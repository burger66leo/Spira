import Foundation

/// The two directional counts are the sole layout input; total/density are derived.
struct TrackStageCounts: Equatable {
    let negative: Int
    let positive: Int
    var total: Int { negative + positive }
    var maximum: Int { max(negative, positive) }
    static let none = Self(negative: 0, positive: 0)
    init(negative: Int, positive: Int) {
        self.negative = max(0, negative); self.positive = max(0, positive)
    }
    init(stages: [TrackStagePresentation]) {
        var negative = 0, positive = 0
        for stage in stages {
            if stage.id < 0 { negative += 1 }
            else if stage.id > 0 { positive += 1 }
        }
        self.init(negative: negative, positive: positive)
    }
}
