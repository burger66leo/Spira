import Foundation

/// Portable declaration of an action that needs a local provider connection.
struct GestureActionSlot: Codable, Equatable, Identifiable {
    var id: String
    var title: String
    var summary: String
    var provider: String
    var capability: String
    var required: Bool
}

/// Binding-owned requirements survive rebinding to actions shared with other profiles.
struct GestureTemplateSlotBinding: Codable, Equatable, Identifiable {
    var slot: GestureActionSlot
    var actionID: String
    var negativeStages: [Int]
    var positiveStages: [Int]
    var tapZoneIDs: [String]? = nil
    var tapTarget: Bool? = nil
    var id: String { slot.id }
}

extension GestureActionSlot {
    private enum CodingKeys: String, CodingKey { case id, title, summary, provider, capability, required }
    init(from decoder: Decoder) throws {
        try checkNativeFields(decoder, ["id", "title", "summary", "provider", "capability", "required"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(String.self, forKey: .id),
            title: try c.decode(String.self, forKey: .title),
            summary: try c.decode(String.self, forKey: .summary),
            provider: try c.decode(String.self, forKey: .provider),
            capability: try c.decode(String.self, forKey: .capability),
            required: try c.decode(Bool.self, forKey: .required))
    }
}

extension GestureTemplateSlotBinding {
    private enum CodingKeys: String, CodingKey { case slot, actionID, negativeStages, positiveStages, tapZoneIDs, tapTarget }
    init(from decoder: Decoder) throws {
        try checkNativeFields(decoder, ["slot", "actionID", "negativeStages", "positiveStages", "tapZoneIDs", "tapTarget"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            slot: try c.decode(GestureActionSlot.self, forKey: .slot),
            actionID: try c.decode(String.self, forKey: .actionID),
            negativeStages: try c.decode([Int].self, forKey: .negativeStages),
            positiveStages: try c.decode([Int].self, forKey: .positiveStages),
            tapZoneIDs: c.contains(.tapZoneIDs) ? try c.decode([String].self, forKey: .tapZoneIDs) : nil,
            tapTarget: c.contains(.tapTarget) ? try c.decode(Bool.self, forKey: .tapTarget) : nil)
    }
}
