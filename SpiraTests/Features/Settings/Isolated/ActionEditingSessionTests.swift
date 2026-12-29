import XCTest

@MainActor final class ActionEditingSessionTests: XCTestCase {
    private func action(_ name: String, id: String = "shared") -> SpiraAction {
        .init(id: id, name: name, icon: "link", configuration: .openURL("https://example.com"))
    }
    func testRapidEditsSerializeAndCoalesceToLatestAcceptedDraft() async throws {
        let session = ActionEditingSession(); session.enter(action("Initial"))
        var writes: [String] = []
        var reply: CheckedContinuation<Void, Never>?
        let save: @MainActor (SpiraAction) async -> Bool = { candidate in
            writes.append(candidate.name)
            if writes.count == 1 { await withCheckedContinuation { reply = $0 } }
            return true
        }
        let task = try XCTUnwrap(session.edit(action("First"), save: save))
        for _ in 0..<100 where reply == nil { await Task.yield() }
        let completion = try XCTUnwrap(reply)
        session.edit(action("Intermediate"), save: save)
        session.edit(action("Latest"), save: save)
        XCTAssertEqual(session.draft?.name, "Latest"); XCTAssertTrue(session.isSaving)
        completion.resume(); await task.value
        XCTAssertEqual(writes, ["First", "Latest"])
        XCTAssertNil(session.draft); XCTAssertFalse(session.isSaving); XCTAssertFalse(session.rejected)
    }
    func testFailedLatestEditRetainsDraftAndAllowsRetry() async throws {
        let session = ActionEditingSession(); session.enter(action("Initial"))
        let candidate = action("Retry")
        let failed = try XCTUnwrap(session.edit(candidate, save: { _ in false }))
        await failed.value
        XCTAssertEqual(session.draft, candidate); XCTAssertTrue(session.rejected); XCTAssertFalse(session.isSaving)
        let retry = try XCTUnwrap(session.edit(candidate, save: { _ in true }))
        await retry.value
        XCTAssertNil(session.draft); XCTAssertFalse(session.rejected)
    }
    func testDepartureDrainsAcceptedEditsWithoutChangingReenteredTargetOrFeedback() async throws {
        let session = ActionEditingSession(); session.enter(action("Initial"))
        var oldReply: CheckedContinuation<Void, Never>?
        var oldWrites: [SpiraAction] = []
        let save: @MainActor (SpiraAction) async -> Bool = { candidate in
            oldWrites.append(candidate)
            if oldWrites.count == 1 { await withCheckedContinuation { oldReply = $0 } }
            return false
        }
        let old = try XCTUnwrap(session.edit(action("Old first"), save: save))
        for _ in 0..<100 where oldReply == nil { await Task.yield() }
        session.edit(action("Old latest"), save: save)
        session.leave()
        XCTAssertNil(session.edit(action("Departed"), save: save))
        session.enter(action("Other", id: "other"))
        XCTAssertNil(session.edit(action("Wrong target"), save: save))
        var newReply: CheckedContinuation<Bool, Never>?
        let current = try XCTUnwrap(session.edit(action("Current", id: "other"), save: { candidate in
            XCTAssertEqual(candidate.id, "other")
            return await withCheckedContinuation { newReply = $0 }
        }))
        for _ in 0..<100 where newReply == nil { await Task.yield() }
        try XCTUnwrap(oldReply).resume(); await old.value
        XCTAssertEqual(oldWrites.map(\.name), ["Old first", "Old latest"])
        XCTAssertTrue(oldWrites.allSatisfy { $0.id == "shared" })
        XCTAssertTrue(session.isSaving); XCTAssertFalse(session.rejected); XCTAssertEqual(session.draft?.name, "Current")
        try XCTUnwrap(newReply).resume(returning: true); await current.value
        XCTAssertFalse(session.isSaving); XCTAssertFalse(session.rejected); XCTAssertNil(session.draft)
    }
}
