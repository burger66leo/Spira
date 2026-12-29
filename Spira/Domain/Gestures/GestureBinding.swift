import Foundation
import SpiraExtensionKit

enum GestureStartRegion: String, Codable, CaseIterable {
    case top, left, right, bottom, center

    /// Fixed trackpad slots. Center belongs exclusively to the two-finger Dial.
    static let edges: [Self] = [.top, .left, .right, .bottom]
}
enum GestureMode: String, Codable { case discrete, continuous }

struct NormalizedRect: Codable, Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    func contains(_ point: Finger) -> Bool {
        point.x >= x && point.x <= x + width && point.y >= y && point.y <= y + height
    }
    func intersects(_ other: NormalizedRect) -> Bool {
        x < other.x + other.width && x + width > other.x &&
        y < other.y + other.height && y + height > other.y
    }
}

typealias GestureStage = ExtensionStage
typealias StagedSelection = Array<ExtensionStage>
typealias ContinuousControl = ExtensionContinuousControl
typealias ShuttleControl = ExtensionShuttleControl
typealias InteractionDefinition = SpiraExtensionKit.InteractionDefinition

struct GestureBinding: Codable, Equatable, Identifiable {
    var id: String
    var startRegion: GestureStartRegion
    var fingerCount: Int
    var triggerSize: EdgeTriggerSize
    var startRect: NormalizedRect {
        EdgeActivationRegion.centeredRect(for: startRegion, depth: triggerSize.depth, length: triggerSize.length)
    }
    var axis: GestureAxis
    var interaction: InteractionDefinition
    var editingPolicy: GestureEditingPolicy = .unrestricted
    var scope: ExecutionScope = .universal
    var origin: ContentOrigin? = nil
    var appearance = ContentAppearanceState()
    /// Canonical values owned by this interaction in memory and on disk.
    var localActions: [SpiraAction] = []
    var slotBindings: [GestureTemplateSlotBinding]? = nil
    var triggerConfiguration: GestureTriggerConfiguration = .init()
    var tuning: ContinuousControlTuning?
    var fullRangeDistance: Double { tuning?.fullRangeDistance ?? ContinuousControlTuning.standardTravel }
    var neutralDistance: Double { tuning?.neutralDistance ?? Self.stageCancelDistance }
    var armingSeconds: Double
    var isEnabled: Bool
    var hapticEnabled: Bool
    var freezePointer: Bool
    init(id: String, startRegion: GestureStartRegion, fingerCount: Int,
         triggerSize: EdgeTriggerSize = .init(), axis: GestureAxis, interaction: InteractionDefinition,
         editingPolicy: GestureEditingPolicy = .unrestricted, scope: ExecutionScope = .universal, origin: ContentOrigin? = nil,
         tuning: ContinuousControlTuning? = nil, armingSeconds: Double,
         isEnabled: Bool, hapticEnabled: Bool, freezePointer: Bool) {
        self.id = id; self.startRegion = startRegion; self.fingerCount = fingerCount
        self.triggerSize = triggerSize; self.axis = axis; self.interaction = interaction.editableCopy
        self.editingPolicy = editingPolicy; self.scope = scope; self.origin = origin
        self.tuning = tuning; self.armingSeconds = armingSeconds
        self.isEnabled = isEnabled; self.hapticEnabled = hapticEnabled; self.freezePointer = freezePointer
    }
    private enum CodingKeys: String, CodingKey {
        case id, startRegion, fingerCount, triggerSize, axis, tuning, armingSeconds, slotBindings
        case hapticEnabled, freezePointer, interaction, editingPolicy, scope, origin, appearance
        case triggerConfiguration, localActions
    }
    init(from decoder: Decoder) throws {
        try checkNativeFields(decoder, ["id", "startRegion", "fingerCount", "triggerSize", "axis", "tuning", "armingSeconds", "hapticEnabled", "freezePointer", "interaction", "editingPolicy", "scope", "origin", "appearance", "triggerConfiguration", "localActions", "slotBindings"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        startRegion = try c.decode(GestureStartRegion.self, forKey: .startRegion)
        fingerCount = try c.decode(Int.self, forKey: .fingerCount)
        triggerSize = try c.decode(EdgeTriggerSize.self, forKey: .triggerSize)
        axis = try c.decode(GestureAxis.self, forKey: .axis)
        tuning = c.contains(.tuning) ? try c.decode(ContinuousControlTuning.self, forKey: .tuning) : nil
        armingSeconds = try c.decode(Double.self, forKey: .armingSeconds)
        isEnabled = true
        hapticEnabled = try c.decode(Bool.self, forKey: .hapticEnabled)
        freezePointer = try c.decode(Bool.self, forKey: .freezePointer)
        triggerConfiguration = (c.contains(.triggerConfiguration) ? try c.decode(GestureTriggerConfiguration.self, forKey: .triggerConfiguration) : .init())
        interaction = try c.decode(InteractionDefinition.self, forKey: .interaction)
        editingPolicy = try c.decode(GestureEditingPolicy.self, forKey: .editingPolicy)
        scope = try c.decode(ExecutionScope.self, forKey: .scope)
        appearance = try c.decode(ContentAppearanceState.self, forKey: .appearance)
        origin = c.contains(.origin) ? try c.decode(ContentOrigin.self, forKey: .origin) : nil
        slotBindings = try c.decodeIfPresent([GestureTemplateSlotBinding].self, forKey: .slotBindings)
        guard tuning?.isValid != false, (tuning != nil) == (ContinuousControlTuning.defaults(for: interaction) != nil) else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid binding-local tuning")) }
        localActions = try c.decodeIfPresent([SpiraAction].self, forKey: .localActions) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if triggerConfiguration != .init() { try c.encode(triggerConfiguration, forKey: .triggerConfiguration) }
        try c.encodeIfPresent(slotBindings, forKey: .slotBindings)
        try c.encode(localActions, forKey: .localActions)
        try c.encode(id, forKey: .id)
        try c.encode(startRegion, forKey: .startRegion)
        try c.encode(fingerCount, forKey: .fingerCount)
        try c.encode(triggerSize, forKey: .triggerSize)
        try c.encode(axis, forKey: .axis)
        try c.encode(interaction, forKey: .interaction)
        try c.encode(editingPolicy, forKey: .editingPolicy)
        try c.encode(scope, forKey: .scope)
        try c.encode(appearance, forKey: .appearance)
        try c.encodeIfPresent(origin, forKey: .origin)
        try c.encodeIfPresent(tuning, forKey: .tuning)
        try c.encode(armingSeconds, forKey: .armingSeconds)
        try c.encode(hapticEnabled, forKey: .hapticEnabled)
        try c.encode(freezePointer, forKey: .freezePointer)
    }

    mutating func remapActions(_ mapping: [String: String]) {
        localActions = localActions.map { original in
            var copy = original
            copy.id = mapping[original.id] ?? original.id
            copy.templateSlot?.id = copy.id
            return copy
        }
        if let id = triggerConfiguration.tapActionID { triggerConfiguration.tapActionID = mapping[id] ?? id }
        if let zones = triggerConfiguration.tapZones {
            triggerConfiguration.tapZones = zones.map { zone in
                var copy = zone; copy.actionID = mapping[zone.actionID] ?? zone.actionID; return copy
            }
        }
        if let slots = slotBindings {
            slotBindings = slots.map { original in
                var copy = original; copy.actionID = mapping[copy.actionID] ?? copy.actionID
                return copy
            }
        }
        interaction = interaction.remappingActions(mapping)
        editingPolicy.remapActions(mapping)
    }

}


extension GestureBinding {
    /// Stages divide the available travel equally around the cancel area.
    static let startBandHalfLength = 0.10
    static let stageCancelDistance = startBandHalfLength

    var fixedOrigin: CGPoint {
        let rect = startRect
        return CGPoint(x: rect.x + rect.width / 2, y: rect.y + rect.height / 2)
    }
    var fixedAxisOrigin: Double { axis == .horizontal ? fixedOrigin.x : fixedOrigin.y }
    /// The configured start region is authoritative, including developer-defined spans.
    var activationRect: NormalizedRect { resolvedTrigger.activationRect }
    func acceptsStart(_ finger: Finger) -> Bool {
        finger.state != 5 && finger.x.isFinite && finger.y.isFinite && activationRect.contains(finger)
    }


}

extension NormalizedRect {
    private enum CodingKeys: String, CodingKey { case x, y, width, height }
    init(from decoder: Decoder) throws {
        try checkNativeFields(decoder, ["x", "y", "width", "height"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            x: try c.decode(Double.self, forKey: .x),
            y: try c.decode(Double.self, forKey: .y),
            width: try c.decode(Double.self, forKey: .width),
            height: try c.decode(Double.self, forKey: .height))
    }
}
