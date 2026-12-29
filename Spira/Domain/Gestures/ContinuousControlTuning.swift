import Foundation
import SpiraExtensionKit

typealias ContinuousResponsePreset = GestureSpeedPreset

extension GestureSpeedPreset {
    func applying(to current: ContinuousControlTuning, isVolume: Bool) -> ContinuousControlTuning {
        var result = current
        result.fullRangeDistance = GestureTuningDescription(calibration: isVolume ? .volume : .standard).recommendation(self).fullRangeDistance
        return result
    }
    static func matching(_ tuning: ContinuousControlTuning, isVolume: Bool) -> Self? {
        GestureTuningDescription(calibration: isVolume ? .volume : .standard).matching(speed: tuning.relativeSpeed)
    }
}

/// Shared by native editing, validation and motion mapping; larger travel means slower response.
struct ContinuousControlTuning: Codable, Equatable {
    static let standardTravel = GestureParameterRegistry.standardTravel
    static let travelRange = GestureParameterRegistry.travelRange
    static let speedRange = GestureParameterRegistry.speedRange
    static let standardNeutralDistance = GestureParameterRegistry.continuousNeutralDefault

    /// Execution deltas use standard-travel units, not a 0...1 percentage.
    static func rangeFraction(normalizedDelta: Double) -> Double {
        normalizedDelta.isFinite ? normalizedDelta / standardTravel : 0
    }

    static func travel(for displacement: Double, neutralDistance: Double, initialOffset: Double = 0) -> Double {
        guard displacement.isFinite, GestureParameterRegistry.continuousNeutralRange.contains(neutralDistance),
              initialOffset.isFinite, initialOffset >= 0 else { return 0 }
        let travel = max(0, abs(displacement) - max(neutralDistance, initialOffset))
        return displacement < 0 ? -travel : travel
    }
    func normalizedDelta(for displacement: Double, neutralDistance: Double, initialOffset: Double = 0) -> Double {
        guard isValid else { return 0 }
        return Self.travel(for: displacement, neutralDistance: neutralDistance, initialOffset: initialOffset)
            * Self.standardTravel / fullRangeDistance
    }

    var fullRangeDistance = standardTravel
    var neutralDistance = standardNeutralDistance
    static func defaults(for interaction: InteractionDefinition) -> Self? {
        switch interaction.operation {
        case .continuous: return .init(fullRangeDistance: 0.55)
        case .shuttle: return .init(fullRangeDistance: 0.25)
        case .staged, .rotary: return nil
        }
    }
    private enum CodingKeys: String, CodingKey { case fullRangeDistance, neutralDistance }
    init(fullRangeDistance: Double = standardTravel, neutralDistance: Double = standardNeutralDistance) {
        self.fullRangeDistance = fullRangeDistance; self.neutralDistance = neutralDistance
    }
    init(from decoder: Decoder) throws {
        try checkNativeFields(decoder, ["fullRangeDistance", "neutralDistance"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fullRangeDistance = try c.decode(Double.self, forKey: .fullRangeDistance)
        neutralDistance = try c.decode(Double.self, forKey: .neutralDistance)
        guard isValid else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid binding-local tuning")) }
    }
    var relativeSpeed: Double { Self.standardTravel / fullRangeDistance }
    var isValid: Bool {
        fullRangeDistance.isFinite && Self.travelRange.contains(fullRangeDistance)
            && neutralDistance.isFinite && GestureParameterRegistry.continuousNeutralRange.contains(neutralDistance)
    }
}


extension GestureBinding {
    func tuningForReplacement(with incoming: InteractionDefinition) -> ContinuousControlTuning? {
        switch (interaction.operation, incoming.operation) {
        case (.continuous, .continuous), (.shuttle, .shuttle): return tuning
        default: return ContinuousControlTuning.defaults(for: incoming)
        }
    }
}
