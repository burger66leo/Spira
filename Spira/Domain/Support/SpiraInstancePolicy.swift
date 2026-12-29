import Foundation

/// Concurrent launches must agree on one input owner; the newest launch wins.
enum SpiraInstancePolicy {
    struct Instance {
        let pid: Int32
        let launchedAt: Date
    }
    static func winner(in instances: [Instance]) -> Int32? {
        instances.max {
            $0.launchedAt == $1.launchedAt ? $0.pid < $1.pid : $0.launchedAt < $1.launchedAt
        }?.pid
    }
}
