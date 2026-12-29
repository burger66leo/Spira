import Foundation
import XCTest

final class ConfigurationDocumentReaderTests: XCTestCase {
    func testCancelledRestorePreservesSnapshotAndStoredBytes() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("config.json"), store = ConfigurationStore(fileURL: root.appendingPathComponent("config.json"))
        let before = store.snapshot(), bytes = try Data(contentsOf: url)
        var incoming = before; incoming.profiles[0].setDialEnabled(false)
        let prepared = try store.configurationEngine.prepare([.replaceDocument(ConfigurationSnapshot.encodeForStorage(incoming))], revision: store.read().revision)
        let gate = ConfigurationCommitGate(); gate.cancel()
        XCTAssertThrowsError(try store.configurationEngine.commit(prepared, gate: gate))
        XCTAssertEqual(store.snapshot(), before); XCTAssertEqual(try Data(contentsOf: url), bytes)
        XCTAssertEqual(ConfigurationStore(fileURL: url).snapshot(), before)
    }

    func testBoundedReaderAcceptsLimitRejectsLargerFilesAndStopsAfterSentinelByte() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("large.json")
        let limit = ConfigurationDocumentLimit.maximumBytes
        let accepted = Data(repeating: 32, count: limit)
        try accepted.write(to: url)
        XCTAssertEqual(try ConfigurationDocumentReader.read(url), accepted)
        try Data(repeating: 32, count: limit * 3).write(to: url)
        XCTAssertThrowsError(try ConfigurationDocumentReader.read(url)) { error in
            guard case ConfigurationOperationError.tooLarge = error else { return XCTFail("Unexpected error: \(error)") }
        }
        var consumed = 0
        XCTAssertThrowsError(try ConfigurationDocumentReader.readChunk { count in
            let size = min(4096, count); consumed += size
            return Data(repeating: 32, count: size)
        })
        XCTAssertEqual(consumed, limit + 1)
        XCTAssertThrowsError(try ConfigurationRecovery.candidate(Data(repeating: 32, count: limit + 1)))
    }
    func testBoundedReaderHandlesEmptyShortReadsAndReadErrors() throws {
        XCTAssertTrue(try ConfigurationDocumentReader.readChunk { _ in Data() }.isEmpty)
        var chunks = [Data("one".utf8), Data("two".utf8), Data()]
        XCTAssertEqual(try ConfigurationDocumentReader.readChunk { _ in chunks.removeFirst() }, Data("onetwo".utf8))
        XCTAssertThrowsError(try ConfigurationDocumentReader.readChunk { _ in throw CocoaError(.fileReadNoPermission) })
    }
}
