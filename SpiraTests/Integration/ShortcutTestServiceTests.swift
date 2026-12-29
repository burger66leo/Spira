import XCTest
import SpiraExtensionKit

final class ShortcutTestServiceTests: XCTestCase {
    @MainActor func testShortcutTestRequiresTargetPermissionAndSuccessfulActivation() async {
        let shortcut = ShortcutSpec(keyCode: 48, modifiers: [.control], display: "⌃⇥")
        var activated = 0, sent = 0
        var permission = false, activation = false
        let service = ShortcutTestService(targetName: "Fixture", permitted: { permission }, activate: {
            activated += 1; return activation
        }, send: { _ in sent += 1; return .sent })
        let denied = await service.test(shortcut)
        XCTAssertEqual(denied, .unavailable); XCTAssertEqual(activated, 0); XCTAssertEqual(sent, 0)
        permission = true
        let failed = await service.test(shortcut)
        XCTAssertEqual(failed, .unavailable); XCTAssertEqual(sent, 0)
        activation = true
        let invalid = await service.test(.init(keyCode: 128, modifiers: [], display: ""))
        XCTAssertEqual(invalid, .invalid); XCTAssertEqual(activated, 1)
        let sentResult = await service.transport.test(shortcut)
        XCTAssertEqual(sentResult, .sent); XCTAssertEqual(sent, 1)
        let missing = await ShortcutTestService().test(shortcut)
        XCTAssertEqual(missing, .unavailable)
    }
    @MainActor func testShortcutTestSuppressionNeverActivatesOrSends() async {
        let service = ShortcutTestService(targetName: "Fixture", suppressed: { true }, permitted: { true },
            activate: { XCTFail("Suppression must preserve focus"); return true },
            send: { _ in XCTFail("Suppressed test must not send"); return .sent })
        let result = await service.test(.init(keyCode: 48, modifiers: [.control], display: "⌃⇥"))
        XCTAssertEqual(result, .suppressed)
    }
    @MainActor func testShortcutTestRechecksPermissionAndRejectsConcurrentRequests() async {
        let shortcut = ShortcutSpec(keyCode: 48, modifiers: [.control], display: "⌃⇥")
        var permission = true, sends = 0
        var activate: CheckedContinuation<Bool, Never>?
        let service = ShortcutTestService(targetName: "Fixture", permitted: { permission }, activate: {
            await withCheckedContinuation { activate = $0 }
        }, send: { _ in sends += 1; return .sent })
        let first = Task { await service.test(shortcut) }
        while activate == nil { await Task.yield() }
        let concurrent = await service.test(shortcut)
        XCTAssertEqual(concurrent, .unavailable)
        permission = false; activate?.resume(returning: true)
        let result = await first.value
        XCTAssertEqual(result, .unavailable); XCTAssertEqual(sends, 0)
    }
    @MainActor func testShortcutTestRechecksValidityAndSuppressionAfterAwaitingActivation() async {
        let shortcut = ShortcutSpec(keyCode: 48, modifiers: [.control], display: "⌃⇥")
        for invalidate in [true, false] {
            var valid = true, suppressed = false, sent = 0
            let service = ShortcutTestService(targetName: "Fixture", suppressed: { suppressed }, permitted: { true },
                activate: { if invalidate { valid = false } else { suppressed = true }; return true },
                send: { _ in sent += 1; return .sent })
            let result = await service.test(shortcut, valid: { valid })
            XCTAssertEqual(result, invalidate ? .unavailable : .suppressed)
            XCTAssertEqual(sent, 0)
        }
    }
    @MainActor func testShortcutTestAwaitsTheActualSendReceipt() async {
        var receipt: CheckedContinuation<ShortcutTestResult, Never>?
        let service = ShortcutTestService(targetName: "Fixture", permitted: { true }, activate: { true },
            send: { _ in await withCheckedContinuation { receipt = $0 } })
        let task = Task { await service.test(.init(keyCode: 48, modifiers: [.control], display: "⌃⇥")) }
        while receipt == nil { await Task.yield() }
        receipt?.resume(returning: .failed)
        let result = await task.value
        XCTAssertEqual(result, .failed)
    }
    func testShortcutTestingWireRoundTripsWithoutGlobalActionExecution() throws {
        let shortcut = ShortcutSpec(keyCode: 48, modifiers: [.control], display: "⌃⇥")
        let request = SettingsServiceRequest(.shortcutTest(shortcut))
        let decoded = try JSONDecoder().decode(SettingsServiceRequest.self, from: JSONEncoder().encode(request))
        guard case .shortcutTest(let captured) = decoded.command else { return XCTFail("Wrong command") }
        XCTAssertEqual(captured, shortcut)
        let reply = SettingsServiceReply(id: request.id, shortcutTestResult: .sent)
        XCTAssertEqual(try JSONDecoder().decode(SettingsServiceReply.self, from: JSONEncoder().encode(reply)).shortcutTestResult, .sent)
    }
}
