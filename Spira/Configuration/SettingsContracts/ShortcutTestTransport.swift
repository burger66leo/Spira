import Foundation

enum ShortcutTestResult: String, Codable { case sent, unavailable, invalid, failed, suppressed }
struct ShortcutTestTransport {
    var targetName: String?
    var test: (ShortcutSpec) async -> ShortcutTestResult = { _ in .unavailable }
    static let unavailable = Self()
}
