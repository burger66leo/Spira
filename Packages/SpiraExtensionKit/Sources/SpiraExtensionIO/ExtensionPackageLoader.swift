import Foundation
import SpiraExtensionKit

public struct ExtensionPackageLoader {
    public init() {}
    public static func load(from url: URL) throws -> ExtensionPackage { try Self().load(from: url) }
    public func load(from url: URL) throws -> ExtensionPackage {
        try packageIO(path: url.path) {
            guard url.isFileURL else { throw diagnostic("unsafe_path", url.path, "A local file URL is required.") }
            try rejectSymlink(url)
            let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
            if values.isDirectory == true {
                try checkTree(url)
                let manifestURL = url.appendingPathComponent("manifest.json")
                let manifest: ExtensionManifest = try decode(manifestURL)
                guard manifest.gestures.count <= 256 else { throw diagnostic("package_too_large", "manifest.gestures", "At most 256 gestures are supported.") }
                for (i, path) in manifest.gestures.enumerated() where !ExtensionPackageValidator.validGesturePath(path) {
                    throw diagnostic("unsafe_path", "manifest.gestures.\(i)", "Gesture path must stay inside its package.")
                }
                let gestures: [ExtensionGesture] = try manifest.gestures.map { try decode(url.appendingPathComponent($0)) }
                return ExtensionPackage(manifest: manifest, gestures: gestures)
            }
            guard values.isRegularFile == true else { throw diagnostic("invalid_file_type", url.path, "Package must be a folder or regular JSON file.") }
            return try decode(url)
        }
    }
    private func boundedData(_ url: URL) throws -> Data {
        let maximum = 8 * 1024 * 1024
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        while data.count <= maximum {
            let chunk = try handle.read(upToCount: maximum + 1 - data.count) ?? Data()
            if chunk.isEmpty { break }
            data.append(chunk)
        }
        guard data.count <= maximum else { throw diagnostic("package_too_large", url.path, "JSON files must not exceed 8 MiB.") }
        return data
    }
    private func decode<T: Decodable>(_ url: URL) throws -> T {
        try rejectSymlink(url)
        let attributes = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard attributes.isRegularFile == true else { throw diagnostic("invalid_file_type", url.path, "Expected a regular JSON file.") }
        guard (attributes.fileSize ?? 0) <= 8 * 1024 * 1024 else { throw diagnostic("package_too_large", url.path, "JSON files must not exceed 8 MiB.") }
        do { return try JSONDecoder().decode(T.self, from: boundedData(url)) }
        catch let error as ExtensionDiagnostic { throw error }
        catch let error as DecodingError {
            let path: [CodingKey]; let detail: String
            switch error {
            case .keyNotFound(let key, let context): path = context.codingPath + [key]; detail = "Required field is missing."
            case .typeMismatch(_, let context): path = context.codingPath; detail = "Field has an incompatible JSON type."
            case .valueNotFound(_, let context): path = context.codingPath; detail = "Required field is null."
            case .dataCorrupted(let context): path = context.codingPath; detail = "JSON is malformed or contains an invalid value."
            @unknown default: path = []; detail = "Cannot decode JSON."
            }
            throw diagnostic("malformed_json", path.isEmpty ? url.lastPathComponent : wirePath(path), detail)
        }
    }
}

func diagnostic(_ code: String, _ path: String, _ message: String) -> ExtensionDiagnostic { .init(code: code, path: path, message: message) }
private func wirePath(_ keys: [CodingKey]) -> String { keys.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".") }
func packageIO<T>(path: String, _ operation: () throws -> T) throws -> T {
    do { return try operation() }
    catch let error as ExtensionDiagnostic { throw error }
    catch let error as ExtensionPackageError { throw error }
    catch { throw diagnostic("io_error", path, error.localizedDescription) }
}
// Check every supplied path component before Foundation reads through it. The root's
// ancestor chain also matters: a symlinked repository parent must not redirect writes.
func rejectSymlink(_ url: URL) throws {
    var cursor = url.path
    while cursor != "/" && !cursor.isEmpty {
        if let attributes = try? FileManager.default.attributesOfItem(atPath: cursor), attributes[.type] as? FileAttributeType == .typeSymbolicLink {
            // Foundation canonicalizes macOS's protected /private aliases back to
            // /var and /tmp on older deployment targets. Permit only those exact
            // operating-system links, never an author-controlled symlink.
            let systemAliases = ["/var": "private/var", "/tmp": "private/tmp", "/etc": "private/etc"]
            if let target = systemAliases[cursor], (try? FileManager.default.destinationOfSymbolicLink(atPath: cursor)) == target {
                cursor = (cursor as NSString).deletingLastPathComponent
                continue
            }
            throw diagnostic("symlink_not_allowed", cursor, "Symbolic links are not allowed in package or repository paths.")
        }
        cursor = (cursor as NSString).deletingLastPathComponent
    }
}
func checkTree(_ root: URL) throws {
    try rejectSymlink(root)
    var failure: Error?
    guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey], errorHandler: { _, error in failure = error; return false }) else { throw diagnostic("io_error", root.path, "Cannot enumerate package folder.") }
    var count = 0
    for case let url as URL in enumerator {
        count += 1
        guard count <= 4096 else { throw diagnostic("package_too_large", root.path, "Package has too many files.") }
        let values = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey])
        if values.isSymbolicLink == true { throw diagnostic("symlink_not_allowed", url.path, "Package folders cannot contain symbolic links.") }
        if values.isDirectory != true && values.isRegularFile != true { throw diagnostic("invalid_file_type", url.path, "Package folders can contain only regular files and directories.") }
    }
    if let failure { throw failure }
}
