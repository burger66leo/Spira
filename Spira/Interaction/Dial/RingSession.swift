import Foundation

/// Menu navigation state. Touch recognition remains unaware of actions and views.
final class RingSession {
    let items: [RingItem]
    private(set) var selectedIndex: Int?
    private(set) var progress = 0.0
    private(set) var dialPhase = 0.0
    private(set) var dialTravel = 0.0
    private var step = 0
    private let sensitivity: Double
    let handedness: DialHandedness
    var snapshot: RingSnapshot {
        .init(items: items, dialTravel: dialTravel, selectedIndex: selectedIndex, handedness: handedness)
    }
    var selectedItem: RingItem? {
        guard let selectedIndex, items.indices.contains(selectedIndex) else { return nil }
        return items[selectedIndex]
    }

    convenience init(dial: ResolvedDial, sensitivity: Double = 1, handedness: DialHandedness = .right) {
        self.init(binding: dial.resolved(configuration: .init(rotationSensitivity: sensitivity, dialHandedness: handedness)))
    }
    init(binding: CompiledInteraction) {
        guard case .rotation(let rotation) = binding.input,
              case .commandSelection(.rotaryMenu) = binding.behavior else {
            preconditionFailure("RingSession requires a resolved rotary command selection")
        }
        items = Array(binding.commandActions.prefix(5)).map(RingItem.init)
        sensitivity = rotation.sensitivity
        handedness = rotation.handedness
    }
    /// Quantization and crossed detents are menu policy, independent of touch geometry.
    @discardableResult
    func select(progress: Double) -> Int {
        let travel = RotationSettings.travel(for: progress * handedness.rotationSign, sensitivity: sensitivity)
        dialTravel = travel
        let phase = DialSelection.phase(for: travel, actionCount: items.count)
        let next = DialSelection.step(for: phase, actionCount: items.count)
        let crossed = abs(next - step); step = next
        update(progress: progress, selectedIndex: DialSelection.actionIndex(for: next, actionCount: items.count), dialPhase: phase)
        return crossed
    }
    func update(progress: Double, selectedIndex: Int?, dialPhase: Double = 0) {
        self.progress = progress
        self.selectedIndex = selectedIndex
        self.dialPhase = dialPhase
    }
}
