import Foundation
import RealityKit

struct TrackpadAssetLoader {
    let bundle: Bundle
    @MainActor func load() async throws -> Entity {
        guard let url = bundle.url(forResource: "MagicTrackpad", withExtension: "usdc") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let entity = try await Entity(contentsOf: url)
        try Task.checkCancellation()
        let extents = entity.visualBounds(relativeTo: nil).extents
        guard extents.x.isFinite, extents.y.isFinite, extents.z.isFinite,
              extents.x > 0, extents.y > 0, extents.z > 0 else { throw CocoaError(.fileReadCorruptFile) }
        return entity
    }
}
