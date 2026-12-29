import Foundation

public struct ExtensionEdgeDefinition: Codable, Equatable {
    public var category: String
    public var axis: String?
    public var interaction: InteractionDefinition
    public init(category: String, axis: String? = nil, interaction: InteractionDefinition) {
        self.category = category; self.axis = axis; self.interaction = interaction
    }
    private enum CodingKeys: String, CodingKey { case category, axis, interaction }
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, ["category", "axis", "interaction"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        category = try c.decode(String.self, forKey: .category); axis = try c.decodeIfPresent(String.self, forKey: .axis)
        interaction = try c.decode(InteractionDefinition.self, forKey: .interaction)
    }
}

public struct ExtensionDialDefinition: Codable, Equatable {
    public var operationIDs: [String]
    public init(operationIDs: [String]) { self.operationIDs = operationIDs }
    private enum CodingKeys: String, CodingKey { case operationIDs }
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, ["operationIDs"])
        operationIDs = try decoder.container(keyedBy: CodingKeys.self).decode([String].self, forKey: .operationIDs)
    }
}

public struct ExtensionGesture: Codable, Equatable {
    public enum Kind: String, Codable { case edge, dial }
    public enum Definition: Equatable { case edge(ExtensionEdgeDefinition), dial(ExtensionDialDefinition) }
    public var id: String
    public var title: [String: String]
    public var summary: [String: String]
    public var icon: ExtensionIcon?
    public var definition: Definition
    public var type: Kind { if case .edge = definition { return .edge }; return .dial }
    public var operationIDs: [String] {
        let ids: [String]
        switch definition { case .edge(let edge): ids = edge.interaction.actionIDs; case .dial(let dial): ids = dial.operationIDs }
        var seen = Set<String>(); return ids.filter { seen.insert($0).inserted }
    }
    public init(id: String, title: [String: String], summary: [String: String], definition: Definition, icon: ExtensionIcon? = nil) {
        self.id = id; self.title = title; self.summary = summary; self.definition = definition; self.icon = icon
    }
    private enum CodingKeys: String, CodingKey { case id, type, title, summary, icon, definition }
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, ["id", "type", "title", "summary", "icon", "definition"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id); title = try c.decode([String: String].self, forKey: .title)
        summary = try c.decode([String: String].self, forKey: .summary); icon = c.contains(.icon) ? try c.decode(ExtensionIcon.self, forKey: .icon) : nil
        switch try c.decode(Kind.self, forKey: .type) {
        case .edge: definition = .edge(try c.decode(ExtensionEdgeDefinition.self, forKey: .definition))
        case .dial: definition = .dial(try c.decode(ExtensionDialDefinition.self, forKey: .definition))
        }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(type, forKey: .type); try c.encode(title, forKey: .title)
        try c.encode(summary, forKey: .summary); try c.encodeIfPresent(icon, forKey: .icon)
        switch definition { case .edge(let edge): try c.encode(edge, forKey: .definition); case .dial(let dial): try c.encode(dial, forKey: .definition) }
    }
}

public struct ExtensionConfiguration: Codable, Equatable {
    public struct Edge: Codable, Equatable {
        public var region: String
        public var gestureID: String
        public init(region: String, gestureID: String) { self.region = region; self.gestureID = gestureID }
        private enum CodingKeys: String, CodingKey { case region, gestureID }
        public init(from decoder: Decoder) throws {
            try checkFields(decoder, ["region", "gestureID"])
            let c = try decoder.container(keyedBy: CodingKeys.self)
            region = try c.decode(String.self, forKey: .region); gestureID = try c.decode(String.self, forKey: .gestureID)
        }
    }
    public var id: String
    public var title: [String: String]
    public var summary: [String: String]
    public var edges: [Edge]
    public var dialGestureID: String?
    public init(id: String, title: [String: String], summary: [String: String], edges: [Edge] = [], dialGestureID: String? = nil) {
        self.id = id; self.title = title; self.summary = summary; self.edges = edges; self.dialGestureID = dialGestureID
    }
    private enum CodingKeys: String, CodingKey { case id, title, summary, edges, dialGestureID }
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, ["id", "title", "summary", "edges", "dialGestureID"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id); title = try c.decode([String: String].self, forKey: .title)
        summary = try c.decode([String: String].self, forKey: .summary); edges = try c.decode([Edge].self, forKey: .edges)
        dialGestureID = try c.decodeIfPresent(String.self, forKey: .dialGestureID)
    }
}
