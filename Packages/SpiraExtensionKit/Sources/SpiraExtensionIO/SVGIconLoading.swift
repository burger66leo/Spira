import Foundation
import SpiraExtensionKit

public extension ExtensionSVGIcon {
    static func load(from url: URL) throws -> Self {
        try packageIO(path: url.path) {
            guard url.isFileURL else { throw diagnostic("unsafe_path", url.path, "A local SVG file is required.") }
            try rejectSymlink(url)
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true else {
                throw diagnostic("invalid_icon_file", url.path, "A regular local SVG file is required.")
            }
            guard (values.fileSize ?? Int.max) <= maximumBytes else {
                throw diagnostic("icon_too_large", url.path, "SVG source exceeds 128 KiB.")
            }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let bytes = try handle.read(upToCount: maximumBytes + 1) ?? Data()
            guard bytes.count <= maximumBytes else { throw diagnostic("icon_too_large", url.path, "SVG source exceeds 128 KiB.") }
            // String(data:encoding:) strips a UTF-8 BOM. Decode scalar-for-scalar and
            // reject replacement decoding so accepted bytes remain exactly recoverable.
            let source = String(decoding: bytes, as: UTF8.self)
            guard source.utf8.elementsEqual(bytes) else {
                throw diagnostic("invalid_icon_svg", url.path, "A valid UTF-8 SVG is required.")
            }
            return try Self(source: source, path: url.lastPathComponent)
        }
    }
}
