import XCTest
import Darwin
import SpiraExtensionKit
@testable import SpiraControlClient

final class ControlSocketTests: XCTestCase {
    func testSocketTransportVerifiesExecutableAndCorrelatesResponse() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let app = root.appendingPathComponent("Spira.app")
        let executable = app.appendingPathComponent("Contents/MacOS/Spira")
        try FileManager.default.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: executable.path, withDestinationPath: XCTUnwrap(ControlSocket.executable(getpid())))
        defer { try? FileManager.default.removeItem(at: root) }
        let listener = try ControlSocketListener(appPath: app.path) { .init(request: $0, data: .string("received")) }
        defer { listener.stop() }
        let reply = try ControlSocket.perform(.init(command: "app.status"), appPath: app.path)
        XCTAssertTrue(reply.ok); XCTAssertEqual(reply.data.string, "received")
        try FileManager.default.removeItem(at: executable)
        try FileManager.default.createSymbolicLink(atPath: executable.path, withDestinationPath: "/bin/false")
        XCTAssertThrowsError(try ControlSocket.perform(.init(command: "app.status"), appPath: app.path)) { error in
            XCTAssertEqual((error as? ControlFailure)?.code, "control.wrong_app")
        }
    }
    func testClientRejectsRetiredControlAndCLIResponseVersions() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let app = root.appendingPathComponent("Spira.app")
        let executable = app.appendingPathComponent("Contents/MacOS/Spira")
        try FileManager.default.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: executable.path, withDestinationPath: XCTUnwrap(ControlSocket.executable(getpid())))
        defer { try? FileManager.default.removeItem(at: root) }
        for retiredControl in [true, false] {
            let listener = try ControlSocketListener(appPath: app.path) { request in
                var response = ControlResponse(request: request)
                if retiredControl { response.controlProtocolVersion = ControlProtocol.version - 1 }
                else { response.cliProtocolVersion = ControlProtocol.cliVersion - 1 }
                return response
            }
            defer { listener.stop() }
            XCTAssertThrowsError(try ControlSocket.perform(.init(command: "app.status"), appPath: app.path)) { error in
                XCTAssertEqual((error as? ControlFailure)?.code, "control.invalid_response")
            }
        }
    }

    func testActiveEndpointCannotBeStolenAndStopRemovesOwnedSocket() throws {
        let app = "/tmp/Spira-ControlTest-" + UUID().uuidString + ".app"
        let listener = try ControlSocketListener(appPath: app) { .init(request: $0) }
        XCTAssertThrowsError(try ControlSocketListener(appPath: app) { .init(request: $0) })
        XCTAssertTrue(FileManager.default.fileExists(atPath: ControlSocket.endpoint(appPath: app).path))
        listener.stop(); listener.stop()
        XCTAssertFalse(FileManager.default.fileExists(atPath: ControlSocket.endpoint(appPath: app).path))
    }
    func testProtocolRejectsUnknownFieldsAndVersions() throws {
        for text in [#"{"id":"00000000-0000-0000-0000-000000000001","command":"app.status","arguments":{},"controlProtocolVersion":10}"#,
                     #"{"id":"00000000-0000-0000-0000-000000000001","command":"app.status","arguments":{},"controlProtocolVersion":7}"#,
                     #"{"id":"00000000-0000-0000-0000-000000000001","command":"app.status","arguments":{},"controlProtocolVersion":99}"#,
                     #"{"id":"00000000-0000-0000-0000-000000000001","command":"app.status","arguments":{},"controlProtocolVersion":8,"extra":true}"#] {
            XCTAssertThrowsError(try JSONDecoder().decode(ControlRequest.self, from: Data(text.utf8)))
        }
        XCTAssertThrowsError(try ControlOperationRegistry.validate(.object(["id": .string("x"), "type": .string("execute")])) )
    }
    func testControlJSONPreservesSDKIntegerVersionsBeyondDoublePrecision() throws {
        let bytes = Data(#"{"version":9007199254740993,"maximum":9223372036854775807,"fraction":0.125,"enabled":true}"#.utf8)
        let value = try JSONDecoder().decode(ControlValue.self, from: bytes)
        let output = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
        XCTAssertTrue(output.contains("9007199254740993"))
        XCTAssertTrue(output.contains("9223372036854775807"))
        XCTAssertEqual(value["fraction"].number, 0.125)
        XCTAssertEqual(value["enabled"].bool, true)
    }

    func testAsynchronousHandlerIsCancelledWhenClientTimesOut() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let app = root.appendingPathComponent("Spira.app")
        let executable = app.appendingPathComponent("Contents/MacOS/Spira")
        try FileManager.default.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: executable.path, withDestinationPath: XCTUnwrap(ControlSocket.executable(getpid())))
        defer { try? FileManager.default.removeItem(at: root) }
        let started = expectation(description: "discovery started"), cancelled = expectation(description: "discovery cancelled")
        let listener = try ControlSocketListener(appPath: app.path, asynchronousHandler: { _, _ in
            started.fulfill()
            return { cancelled.fulfill() }
        })
        defer { listener.stop() }
        XCTAssertThrowsError(try ControlSocket.perform(.init(command: "app.resolve", arguments: .object(["query": .string("Editor")])), appPath: app.path, timeout: 1))
        wait(for: [started, cancelled], timeout: 3)
    }

}
