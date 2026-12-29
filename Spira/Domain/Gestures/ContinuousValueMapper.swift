import Foundation
import SpiraExtensionKit

/// Stateful numeric mapping only. Owns no provider, preferences, UI or rollback policy.
struct ContinuousValueMapper {
    struct Output { let value: Double }
    private let initial: Double
    private let minimum: Double
    private let maximum: Double
    init?(initial: Double, mapping: ExtensionValueMapping?) {
        guard initial.isFinite, (0...1).contains(initial), mapping?.diagnostics().isEmpty ?? true else { return nil }
        self.initial = initial
        minimum = mapping?.minimum ?? 0
        maximum = mapping?.maximum ?? 1
    }
    func update(normalizedDelta: Double) -> Output? {
        guard normalizedDelta.isFinite else { return nil }
        if normalizedDelta == 0 { return .init(value: initial) }
        return .init(value: min(maximum, max(minimum,
            initial + ContinuousControlTuning.rangeFraction(normalizedDelta: normalizedDelta) * (maximum - minimum))))
    }
}
