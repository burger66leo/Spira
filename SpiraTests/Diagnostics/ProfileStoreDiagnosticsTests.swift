import XCTest
import Foundation

final class ProfileStoreDiagnosticsTests: XCTestCase {
    private final class ReadTimes: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [Double] = []
        private var overlapping: [Double] = []
        private var writing = false
        func setWriting(_ value: Bool) { lock.lock(); writing = value; lock.unlock() }
        func writesActive() -> Bool { lock.lock(); defer { lock.unlock() }; return writing }
        func overlappingSnapshot() -> [Double] { lock.lock(); defer { lock.unlock() }; return overlapping }
        func add(_ value: Double, duringWrites: Bool) {
            lock.lock(); values.append(value)
            if duringWrites { overlapping.append(value) }
            lock.unlock()
        }
        func snapshot() -> [Double] { lock.lock(); defer { lock.unlock() }; return values }
    }
    @MainActor func testSaveAndSnapshotProbe() async throws {
        guard let path = ProcessInfo.processInfo.environment["SPIRA_PROFILESTORE_PROBE_DIR"] else {
            throw XCTSkip("An explicit diagnostic destination is required")
        }
        let root = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let store = ConfigurationStore(fileURL: scratch.appendingPathComponent("config.json"))
        let before = try XCTUnwrap(ProcessFootprint.read())
        let readTimes = ReadTimes()
        let readerReady = DispatchSemaphore(value: 0)
        let reads = DispatchGroup()
        reads.enter()
        DispatchQueue(label: "spira.profile-probe-reader").async {
            readerReady.signal()
            for _ in 0..<5000 {
                let duringWrites = readTimes.writesActive()
                let start = ProcessInfo.processInfo.systemUptime
                _ = store.snapshot()
                readTimes.add((ProcessInfo.processInfo.systemUptime - start) * 1000, duringWrites: duringWrites)
                Thread.sleep(forTimeInterval: 0.0002)
            }
            reads.leave()
        }
        XCTAssertEqual(readerReady.wait(timeout: .now() + 5), .success)
        readTimes.setWriting(true)
        var writeTimes: [Double] = []
        var peak = before
        for _ in 0..<200 {
            let previous = store.snapshot()
            var next = previous
            next.profiles[1].isEnabled.toggle()
            let start = ProcessInfo.processInfo.systemUptime
            try store.commit(next, previous: previous)
            writeTimes.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
            peak = max(peak, ProcessFootprint.read() ?? 0)
        }
        readTimes.setWriting(false)
        await withCheckedContinuation { continuation in
            reads.notify(queue: .global()) { continuation.resume() }
        }
        let persisted = try JSONDecoder().decode(SpiraConfiguration.self, from: Data(contentsOf: store.fileURL))
        XCTAssertEqual(persisted, store.snapshot())
        let reader = readTimes.snapshot()
        let overlapping = readTimes.overlappingSnapshot()
        XCTAssertFalse(overlapping.isEmpty)
        XCTAssertEqual(reader.count, 5000)
        func stats(_ values: [Double]) -> [String: Double] {
            let sorted = values.sorted()
            return ["meanMilliseconds": values.reduce(0,+)/Double(values.count),
                "p95Milliseconds": sorted[Int(Double(sorted.count-1)*0.95)], "maxMilliseconds": sorted.last!]
        }
        #if DEBUG
        let buildConfiguration = "Debug"
#else
        let buildConfiguration = "Release"
#endif
        let report: [String: Any] = ["schemaVersion": 1, "executionEnvironment": "unhosted-xctest",
            "buildConfiguration": buildConfiguration, "writes": writeTimes.count, "reads": reader.count, "writer": stats(writeTimes), "reader": stats(reader),
            "readsDuringWriteBurst": overlapping.count, "readerDuringWriteBurst": stats(overlapping),
            "beforeBytes": before, "peakDuringWritesBytes": peak, "afterBytes": try XCTUnwrap(ProcessFootprint.read()),
            "writeMilliseconds": writeTimes, "readMilliseconds": reader,
            "limits": "Synthetic continuous burst on a temporary file; not interactive gesture latency or production memory acceptance."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted,.sortedKeys])
            .write(to: root.appendingPathComponent("profile-store.json"))
    }
}
