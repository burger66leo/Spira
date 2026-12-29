import Foundation

/// Bounded file I/O only. Parsing, validation and persistence belong to their owners.
enum ConfigurationDocumentReader {
    static func read(_ url: URL) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try readChunk { try handle.read(upToCount: $0) ?? Data() }
    }
    static func readChunk(_ read: (Int) throws -> Data) throws -> Data {
        // Fill only the bounded buffer, including short reads; never read the whole file first.
        var data = Data()
        let capacity = ConfigurationDocumentLimit.maximumBytes + 1
        while data.count < capacity {
            let chunk = try read(capacity - data.count)
            guard !chunk.isEmpty else { break }
            data.append(chunk)
        }
        try ConfigurationDocumentLimit.validate(data)
        return data
    }
}
