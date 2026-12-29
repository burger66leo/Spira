import Foundation

/// Pure signed segmentation shared by positional commands, live controls and previews.
public enum InteractionSegmentation {
    public static func selected(displacement: Double, previous: Int, neutral: Double,
                                negativeBoundaries: [Double], positiveBoundaries: [Double], hysteresis: Double) -> Int {
        guard displacement.isFinite, neutral.isFinite, neutral >= 0, hysteresis.isFinite, hysteresis >= 0, abs(displacement) >= neutral, displacement != 0 else { return 0 }
        let sign = displacement < 0 ? -1 : 1
        let boundaries = sign < 0 ? negativeBoundaries : positiveBoundaries
        guard !boundaries.isEmpty, boundaries.allSatisfy({ $0.isFinite && $0 >= neutral }),
              zip(boundaries, boundaries.dropFirst()).allSatisfy({ $0 < $1 }) else { return 0 }
        let previousMagnitude = previous != Int.min && (sign < 0 ? previous < 0 : previous > 0) ? abs(previous) : 0
        var selected = 1
        for index in boundaries.indices.dropFirst() {
            let boundary = boundaries[index] + (previousMagnitude > index ? -hysteresis : hysteresis)
            if abs(displacement) >= boundary { selected = index + 1 }
        }
        return sign * selected
    }
}

/// A single transition stream: geometry does not dispatch or own command timing.
public struct InteractionSelectionState: Equatable {
    public private(set) var selected: Int = 0
    public init() {}
    public mutating func update(_ next: Int) -> InteractionSelectionTransition? {
        guard next != selected else { return nil }
        let transition = InteractionSelectionTransition(previous: selected, selected: next)
        selected = next; return transition
    }
}
public struct InteractionSelectionTransition: Equatable {
    public let previous: Int
    public let selected: Int
    public var crossed: Int {
        let distance = selected.subtractingReportingOverflow(previous)
        return distance.overflow || distance.partialValue == Int.min ? Int.max : abs(distance.partialValue)
    }
}
