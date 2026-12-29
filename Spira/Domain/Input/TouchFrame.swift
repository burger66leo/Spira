import Foundation

struct Finger: Codable, Equatable {
    static func isActiveTouchState(_ state: Int32) -> Bool { state == 3 || state == 4 || state == 5 }

    let id: Int32
    let state: Int32
    let x: Double
    let y: Double
    init(id: Int32, x: Double, y: Double, state: Int32 = 4) {
        self.id = id
        self.state = state
        self.x = x
        self.y = y
    }
}

/// Diagnostic correlation only; never used as gesture time or admission authority.
struct InputTrace: Codable, Equatable {
    let id: UInt64
    let start: Double
}

struct TouchFrame {
    let deviceID: UInt
    var trace: InputTrace? = nil
    let time: Double
    let fingers: [Finger]
    var hasLiveContacts: Bool { fingers.contains { $0.state != 5 } }
    var isTimeout = false
    // Unfiltered hardware count; nil for authored/synthetic frames.
    var rawContactCount: Int? = nil
}
