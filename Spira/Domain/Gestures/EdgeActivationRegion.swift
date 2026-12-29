import Foundation
import SpiraExtensionKit

/// Shared trigger dimensions, expressed as fractions of the trackpad surface.
struct EdgeTriggerSize: Codable, Equatable {
    var depth: Double = GestureRegionSize.medium.depth
    var length: Double = GestureRegionSize.medium.span

    init(depth: Double = GestureRegionSize.medium.depth, length: Double = GestureRegionSize.medium.span) {
        self.depth = depth
        self.length = length
    }

    private enum CodingKeys: String, CodingKey { case depth, length }
    init(from decoder: Decoder) throws {
        try checkNativeFields(decoder, ["depth", "length"])
        let values = try decoder.container(keyedBy: CodingKeys.self)
        depth = try values.decode(Double.self, forKey: .depth)
        length = try values.decode(Double.self, forKey: .length)
    }

    var isValid: Bool {
        depth.isFinite && length.isFinite &&
            GestureParameterRegistry.regionDepthRange.contains(depth) &&
            GestureParameterRegistry.regionSpanRange.contains(length)
    }
}

extension GestureStartRegion {
    var requiredAxis: GestureAxis? {
        switch self {
        case .left, .right: .vertical
        case .top, .bottom: .horizontal
        case .center: nil
        }
    }
}

/// Adapts the existing rectangle; there is no second persisted region representation.
struct EdgeActivationRegion {
    static let depthOptions = GestureRegionSize.allCases.map(\.depth)
    static let spanOptions = GestureRegionSize.allCases.map(\.span)
    static let standardDepth = GestureRegionSize.medium.depth
    static let standardSpan = GestureRegionSize.medium.span

    static func standardRect(for edge: GestureStartRegion) -> NormalizedRect {
        centeredRect(for: edge, depth: standardDepth, length: standardSpan)
    }

    /// Resolves the shared edge dimensions around the physical midpoint of an edge.
    static func centeredRect(for edge: GestureStartRegion, depth: Double, length: Double) -> NormalizedRect {
        var region = EdgeActivationRegion(edge: edge, rect: .init(x: 0, y: 0, width: 1, height: 1))
        region.depth = depth
        region.length = length
        region.center = 0.5
        return region.rect(for: edge)
    }

    var depth: Double
    var length: Double
    var center: Double
    init(edge: GestureStartRegion, rect: NormalizedRect) {
        let vertical = edge == .left || edge == .right
        depth = vertical ? rect.width : rect.height
        length = vertical ? rect.height : rect.width
        center = vertical ? rect.y + rect.height / 2 : rect.x + rect.width / 2
    }
    func rect(for edge: GestureStartRegion) -> NormalizedRect {
        let depth = min(1, max(0.005, self.depth))
        let length = min(1, max(0.01, self.length))
        let center = min(1 - length / 2, max(length / 2, self.center))
        let origin = center - length / 2
        switch edge {
        case .left: return .init(x: 0, y: origin, width: depth, height: length)
        case .right: return .init(x: 1 - depth, y: origin, width: depth, height: length)
        case .top: return .init(x: origin, y: 1 - depth, width: length, height: depth)
        case .bottom: return .init(x: origin, y: 0, width: length, height: depth)
        case .center: return .init(x: origin, y: origin, width: length, height: length)
        }
    }
}
