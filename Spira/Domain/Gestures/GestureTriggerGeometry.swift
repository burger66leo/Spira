import Foundation
import SpiraExtensionKit

/// Resolved trigger geometry is shared by routing, recognition and presentation.
struct GestureTriggerGeometry {
    let activationRect: NormalizedRect
    let configuration: GestureTriggerConfiguration
    let fixedOrigin: CGPoint
    let axis: GestureAxis

    init(binding: GestureBinding) {
        configuration = binding.triggerConfiguration
        fixedOrigin = binding.fixedOrigin
        axis = binding.axis
        if configuration.coverage == .wholeEdge {
            var region = EdgeActivationRegion(edge: binding.startRegion, rect: binding.startRect)
            region.center = 0.5
            region.length = 1 - configuration.cornerInset * 2
            activationRect = region.rect(for: binding.startRegion)
        } else { activationRect = binding.startRect }
    }
    func origin(contact: CGPoint?) -> CGPoint {
        configuration.reference == .contact ? (contact ?? fixedOrigin) : fixedOrigin
    }
    func tapAction(at point: CGPoint) -> String? {
        let coordinate = axis == .horizontal ? point.x : point.y
        if let zones = configuration.tapZones {
            return zones.first { coordinate >= $0.lower && (coordinate < $0.upper || $0.upper == 1 && coordinate == 1) }?.actionID
        }
        return configuration.tapActionID
    }
}

extension GestureBinding {
    var resolvedTrigger: GestureTriggerGeometry { .init(binding: self) }
    var triggerActionIDs: [String] {
        ((triggerConfiguration.tapActionID.map { [$0] } ?? []) + (triggerConfiguration.tapZones ?? []).map(\.actionID)).filter { !$0.isEmpty }
    }

}

extension GestureTriggerConfiguration {
    func remappingActions(_ mapping: [String: String]) -> Self {
        var copy = self
        if let id = tapActionID { copy.tapActionID = mapping[id] ?? id }
        copy.tapZones = tapZones?.map { zone in
            var result = zone; result.actionID = mapping[zone.actionID] ?? zone.actionID; return result
        }
        return copy
    }
}
