import Foundation
import XCTest
@testable import SpiraExtensionKit

final class ExecutionScopeTests: XCTestCase {
    func testDestinationAndForegroundUseExactIdentity() throws {
        let restricted = ExecutionScope.applications(bundleIdentifiers: ["com.canva.affinity"])
        for value in [nil, "com.example.Editor", "COM.CANVA.AFFINITY"] as [String?] {
            XCTAssertFalse(restricted.allows(destination: value))
            XCTAssertFalse(restricted.allows(foreground: value))
        }
        XCTAssertTrue(restricted.allows(destination: "com.canva.affinity"))
        XCTAssertTrue(restricted.allows(foreground: "com.canva.affinity"))
        XCTAssertTrue(ExecutionScope.universal.allows(destination: nil))
        XCTAssertTrue(ExecutionScope.universal.allows(foreground: nil))
        for value in [ExecutionScope.universal, restricted] {
            XCTAssertEqual(try JSONDecoder().decode(ExecutionScope.self, from: JSONEncoder().encode(value)), value)
        }
    }
    func testMultipleAppsHaveCanonicalOrderAndIntersectWithoutSiblingNarrowing() throws {
        let scope = ExecutionScope.applications(bundleIdentifiers: ["org.mozilla.firefox", "com.apple.Safari"])
        let reversed = ExecutionScope.applications(bundleIdentifiers: ["com.apple.Safari", "org.mozilla.firefox"])
        XCTAssertEqual(scope, reversed)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        XCTAssertEqual(try encoder.encode(scope), try encoder.encode(reversed))
        XCTAssertTrue(scope.allows(destination: "org.mozilla.firefox"))
        XCTAssertFalse(scope.allows(destination: nil))
        XCTAssertFalse(scope.allows(foreground: "ORG.MOZILLA.FIREFOX"))
        let child = ExecutionScope.applications(bundleIdentifiers: ["org.mozilla.firefox", "com.google.Chrome"])
        XCTAssertEqual(try scope.combined(with: child), .applications(bundleIdentifiers: ["org.mozilla.firefox"]))
        XCTAssertEqual(scope.bundleIdentifiers, ["com.apple.Safari", "org.mozilla.firefox"])
        for ids in [[], ["com.apple.Safari", "com.apple.Safari"], ["com.apple.*"]] as [[String]] {
            XCTAssertFalse(ExecutionScope.applications(bundleIdentifiers: ids).isValid)
            let bytes = try JSONSerialization.data(withJSONObject: ["kind": "applications", "bundleIdentifiers": ids])
            XCTAssertThrowsError(try JSONDecoder().decode(ExecutionScope.self, from: bytes))
        }
    }

    func testExtractionNeverWidensARestriction() throws {
        let affinity = ExecutionScope.applications(bundleIdentifiers: ["com.canva.affinity"])
        XCTAssertEqual(try affinity.combined(with: .universal), affinity)
        XCTAssertEqual(try ExecutionScope.universal.combined(with: affinity), affinity)
        XCTAssertEqual(try affinity.combined(with: affinity), affinity)
        XCTAssertEqual(try ExecutionScope.universal.combined(with: .universal), .universal)
        XCTAssertThrowsError(try affinity.combined(with: .applications(bundleIdentifiers: ["com.apple.Safari"])))
    }
    func testStrictShapeRejectsAmbiguousAndUnsupportedRestrictions() {
        for json in ["null", "{}", #"{"kind":"all"}"#, #"{"kind":"universal","bundleIdentifier":null}"#,
            #"{"kind":"universal","displayName":"All Apps"}"#, #"{"kind":"application"}"#,
            #"{"kind":"application","bundleIdentifier":null}"#, #"{"kind":"application","bundleIdentifier":["com.apple.Safari"]}"#,
            #"{"kind":"application","bundleIdentifier":"com.apple.*"}"#,
            #"{"kind":"application","bundleIdentifier":"com.apple.Safari\n"}"#,
            #"{"kind":"application","bundleIdentifier":"Safari"}"#,
            #"{"kind":"application","bundleIdentifier":"com.apple.Safari","displayName":"Safari"}"#] {
            XCTAssertThrowsError(try JSONDecoder().decode(ExecutionScope.self, from: Data(json.utf8)), json)
        }
        let invalid = ExecutionScope.applications(bundleIdentifiers: ["*"])
        XCTAssertFalse(invalid.allows(destination: "*"))
        XCTAssertThrowsError(try JSONEncoder().encode(invalid))
        XCTAssertThrowsError(try invalid.combined(with: .universal))
    }
}
