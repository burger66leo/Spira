import Foundation

/// A reusable value snapshot, never a live reference from an interaction.
struct SavedActionPreset: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var action: SpiraAction
    private enum CodingKeys: String, CodingKey { case id, name, action }
    init(id: String = UUID().uuidString, name: String, action: SpiraAction) {
        self.id = id; self.name = name; self.action = action
    }
    init(from decoder: Decoder) throws {
        try checkNativeFields(decoder, ["id", "name", "action"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        action = try c.decode(SpiraAction.self, forKey: .action)
    }
    func instantiate() -> SpiraAction {
        var copy = action
        copy.id = UUID().uuidString; copy.templateSlot = nil; copy.name = name
        if case .needsLocalSetup = copy.configuration { copy.isEnabled = true }
        return copy
    }
    func supports(capability: ActionCapability, raycastOnly: Bool) -> Bool {
        action.capability == capability && (!raycastOnly || action.type == .raycastCommand)
    }
}
