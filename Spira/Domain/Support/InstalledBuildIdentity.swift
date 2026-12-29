import Foundation

/// Read only the identity signed into this process's bundle. No checkout or runtime Git fallback.
struct InstalledBuildIdentity: Codable, Equatable {
    enum Status: String, Codable { case available, unavailable }
    var status: Status
    var schemaVersion: Int?
    var sourceRevision: String?
    var sourceContentSHA256: String?
    var dirty: Bool?
    var target: String?
    var version: String?
    var build: String?
    static let unavailable = Self(status: .unavailable)

    static func current(bundle: Bundle = .main) -> Self {
        guard let url = bundle.url(forResource: "SpiraBuildIdentity", withExtension: "json"),
              let data = try? Data(contentsOf: url), let value = try? JSONDecoder().decode(Self.self, from: data),
              value.status == .available, value.schemaVersion == 1,
              value.sourceRevision?.isEmpty == false,
              value.sourceContentSHA256?.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil,
              value.dirty != nil, value.target?.isEmpty == false, value.version?.isEmpty == false, value.build?.isEmpty == false else { return .unavailable }
        return value
    }
}
