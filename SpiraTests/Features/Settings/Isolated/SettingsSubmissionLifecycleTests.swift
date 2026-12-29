import XCTest

@MainActor final class SettingsSubmissionLifecycleTests: XCTestCase {
    func testLeavingAndReenteringKeepsSaveButRejectsOldNavigationAndSavingState() async throws {
        let lifecycle = SettingsSubmissionLifecycle()
        lifecycle.enter()
        var reply: CheckedContinuation<Bool, Never>?
        var saves = 0, navigation = 0
        let old = try XCTUnwrap(lifecycle.submit(apply: {
            let result = await withCheckedContinuation { reply = $0 }
            saves += 1; return result
        }, finished: { navigation += 1 }))
        for _ in 0..<100 where reply == nil { await Task.yield() }
        let oldReply = try XCTUnwrap(reply)
        XCTAssertTrue(lifecycle.isSaving)
        XCTAssertNil(lifecycle.submit(apply: { XCTFail("Duplicate apply"); return true }, finished: {}))
        lifecycle.leave(); lifecycle.enter()
        var newReply: CheckedContinuation<Bool, Never>?
        let current = try XCTUnwrap(lifecycle.submit(apply: {
            await withCheckedContinuation { newReply = $0 }
        }, finished: { navigation += 1 }))
        for _ in 0..<100 where newReply == nil { await Task.yield() }
        oldReply.resume(returning: true); await old.value
        XCTAssertEqual(saves, 1); XCTAssertEqual(navigation, 0)
        XCTAssertTrue(lifecycle.isSaving)
        try XCTUnwrap(newReply).resume(returning: true); await current.value
        XCTAssertEqual(navigation, 1); XCTAssertFalse(lifecycle.isSaving)
    }
    func testImmediateLeaveBeforeSubmissionStartsPreservesSaveWithoutNavigation() async throws {
        let lifecycle = SettingsSubmissionLifecycle()
        lifecycle.enter()
        var saves = 0, navigation = 0
        let submission = try XCTUnwrap(lifecycle.submit(apply: {
            saves += 1; return true
        }, finished: { navigation += 1 }))
        lifecycle.leave()
        await submission.value
        XCTAssertEqual(saves, 1); XCTAssertEqual(navigation, 0)
        XCTAssertFalse(lifecycle.isSaving); XCTAssertFalse(lifecycle.rejected)
    }
    func testSubmissionWaitsForInlineAsyncCompletion() async throws {
        let lifecycle = SettingsSubmissionLifecycle()
        lifecycle.enter()
        var completion: CheckedContinuation<Void, Never>?
        var navigation = 0, returned = false
        let submission = try XCTUnwrap(lifecycle.submit(apply: { true }, finished: {
            await withCheckedContinuation { completion = $0 }
            navigation += 1
        }))
        let waiter = Task { await submission.value; returned = true }
        for _ in 0..<100 where completion == nil { await Task.yield() }
        let finish = try XCTUnwrap(completion)
        XCTAssertFalse(returned); XCTAssertEqual(navigation, 0)
        finish.resume(); await waiter.value
        XCTAssertTrue(returned); XCTAssertEqual(navigation, 1)
    }
    func testFailureAllowsRetryAndCompletionAfterLeaveCannotNavigate() async throws {
        let lifecycle = SettingsSubmissionLifecycle()
        var navigation = 0
        XCTAssertNil(lifecycle.submit(apply: { true }, finished: {}))
        lifecycle.enter()
        let failure = try XCTUnwrap(lifecycle.submit(apply: { false }, finished: { navigation += 1 }))
        await failure.value
        XCTAssertFalse(lifecycle.isSaving); XCTAssertTrue(lifecycle.rejected); XCTAssertEqual(navigation, 0)
        var reply: CheckedContinuation<Bool, Never>?
        let save = try XCTUnwrap(lifecycle.submit(apply: { await withCheckedContinuation { reply = $0 } }, finished: { navigation += 1 }))
        for _ in 0..<100 where reply == nil { await Task.yield() }
        lifecycle.leave()
        try XCTUnwrap(reply).resume(returning: true); await save.value
        XCTAssertFalse(lifecycle.isSaving); XCTAssertEqual(navigation, 0)
    }
    func testSynchronousAdmissionRejectsRapidMixedEntryPointsBeforeTaskStarts() async throws {
        let lifecycle = SettingsSubmissionLifecycle(); lifecycle.enter()
        var saves = 0, navigation = 0
        let first = try XCTUnwrap(lifecycle.submit(apply: { saves += 1; return true }, finished: { navigation += 1 }))
        XCTAssertTrue(lifecycle.isSaving)
        XCTAssertNil(lifecycle.submit(apply: { XCTFail("Repeated click"); return true }, finished: {}))
        XCTAssertFalseValue(await lifecycle.apply({ XCTFail("Concurrent async entry"); return true }))
        XCTAssertNil(lifecycle.failure)
        XCTAssertTrueValue(await first.value)
        XCTAssertEqual(saves, 1); XCTAssertEqual(navigation, 1)
        XCTAssertFalse(lifecycle.isSaving)
    }
    func testAsyncEntryCannotPublishOldFailureOrCompletionIntoNewVisit() async throws {
        for succeeds in [true, false] {
            let lifecycle = SettingsSubmissionLifecycle(); lifecycle.enter()
            var reply: CheckedContinuation<Bool, Never>?
            var completions = 0
            let old = Task { await lifecycle.apply({ await withCheckedContinuation { reply = $0 } }, finished: { completions += 1 }) }
            for _ in 0..<100 where reply == nil { await Task.yield() }
            let completion = try XCTUnwrap(reply)
            lifecycle.leave(); lifecycle.enter(); lifecycle.rejectValidation()
            completion.resume(returning: succeeds)
            XCTAssertFalseValue(await old.value)
            XCTAssertEqual(lifecycle.failure, .validation)
            XCTAssertFalse(lifecycle.isSaving); XCTAssertEqual(completions, 0)
        }
    }
    func testCancellationSuppressesLocalCompletionAfterAcceptedWorkFinishes() async throws {
        let lifecycle = SettingsSubmissionLifecycle(); lifecycle.enter()
        var reply: CheckedContinuation<Bool, Never>?
        var writes = 0, completions = 0
        let task = try XCTUnwrap(lifecycle.submit(apply: {
            let saved = await withCheckedContinuation { reply = $0 }
            writes += 1; return saved
        }, finished: { completions += 1 }))
        for _ in 0..<100 where reply == nil { await Task.yield() }
        task.cancel(); try XCTUnwrap(reply).resume(returning: true)
        XCTAssertFalseValue(await task.value)
        XCTAssertEqual(writes, 1); XCTAssertEqual(completions, 0)
        XCTAssertFalse(lifecycle.isSaving); XCTAssertNil(lifecycle.failure)
        XCTAssertTrueValue(await lifecycle.apply({ true }, finished: { completions += 1 }))
        XCTAssertEqual(completions, 1)
    }
    func testValidationAndPersistenceFeedbackClearOnRetryAndNewVisit() async {
        let lifecycle = SettingsSubmissionLifecycle(); lifecycle.enter()
        lifecycle.rejectValidation(); XCTAssertEqual(lifecycle.failure, .validation)
        XCTAssertFalseValue(await lifecycle.apply({ false }))
        XCTAssertEqual(lifecycle.failure, .persistence)
        XCTAssertTrueValue(await lifecycle.apply({ true }))
        XCTAssertNil(lifecycle.failure)
        lifecycle.rejectValidation(); lifecycle.clearFeedback(); XCTAssertNil(lifecycle.failure)
        lifecycle.rejectValidation(); lifecycle.leave(); lifecycle.enter(); XCTAssertNil(lifecycle.failure)
    }

    func testUnknownSubmissionKeepsRequestIdentityAndCannotBeRetriedAsPersistenceFailure() async throws {
        let lifecycle = SettingsSubmissionLifecycle(); lifecycle.enter()
        let id = UUID()
        var attempts = 0
        let first = try XCTUnwrap(lifecycle.submit(apply: { attempts += 1; return false }, finished: {
            XCTFail("Unknown save cannot navigate as committed")
        }, unknown: { id }))
        XCTAssertFalseValue(await first.value)
        XCTAssertEqual(lifecycle.failure, .unknown(id))
        lifecycle.clearFeedback()
        XCTAssertEqual(lifecycle.failure, .unknown(id))
        XCTAssertNil(lifecycle.submit(apply: { attempts += 1; return true }, finished: {}))
        XCTAssertEqual(attempts, 1)
    }

}
