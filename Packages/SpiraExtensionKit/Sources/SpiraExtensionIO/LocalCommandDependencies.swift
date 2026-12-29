import Foundation
import SpiraExtensionKit

/// File-system preflight only. Availability is a snapshot, never proof of command success.
public struct LocalCommandDependency: Equatable, Codable {
    public enum Kind: String, Codable { case executable, file }
    public let path: String
    public let kind: Kind
    public let isAvailable: Bool
}

public enum LocalCommandDependencies {
    public static func inspect(_ configurations: [ExtensionActionConfiguration]) -> [LocalCommandDependency] {
        var dependencies: [LocalCommandDependency] = []
        let manager = FileManager.default
        func append(_ path: String, _ kind: LocalCommandDependency.Kind) {
            guard !dependencies.contains(where: { $0.path == path && $0.kind == kind }) else { return }
            let regular = (try? URL(fileURLWithPath: path).resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            let available = path.hasPrefix("/") && regular && (kind == .executable ? manager.isExecutableFile(atPath: path) : manager.isReadableFile(atPath: path))
            dependencies.append(.init(path: path, kind: kind, isAvailable: available))
        }
        for configuration in configurations {
            guard case .localCommand(let executable, _, let files) = configuration else { continue }
            append(executable, .executable)
            for file in files { append(file, .file) }
        }
        return dependencies
    }
}
