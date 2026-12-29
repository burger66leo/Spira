import Foundation

enum ShuttleCommand: Equatable { case reverse, stop, forward }

/// Keep effective operation scopes through compilation and deferred dispatch.
struct ShuttleCommands: Equatable {
    let reverse: SpiraAction
    let stop: SpiraAction
    let forward: SpiraAction
    func action(for command: ShuttleCommand) -> SpiraAction {
        switch command { case .reverse: reverse; case .stop: stop; case .forward: forward }
    }
}
