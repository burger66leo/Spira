import XCTest

@MainActor final class MacOSShortcutTests: XCTestCase {
    func testExactTargetMissingRenamedAndDuplicateNamesDoNotExecute() async {
        var names = ["Focus"], runs: [String] = []
        let service = MacOSShortcutService(dependencies: .init(load: { names }, run: { runs.append($0); return .success }))
        let first = await service.execute("Focus", valid: { true })
        XCTAssertEqual(first, .success)
        for values in [["Renamed"], [], ["Focus", "Focus"]] {
            names = values
            let missing = await service.execute("Focus", valid: { true })
            XCTAssertEqual(missing.receipt.status, .unavailable)
        }
        XCTAssertEqual(runs, ["Focus"])
    }
    func testValidityIsRecheckedAfterCatalogAndAcceptedCompletionSurvivesForegroundChange() async {
        var valid = true, runs = 0
        let invalidated = MacOSShortcutService(dependencies: .init(load: { valid = false; return ["Focus"] }, run: { _ in runs += 1; return .success }))
        let suppressed = await invalidated.execute("Focus", valid: { valid })
        XCTAssertEqual(suppressed, .suppressed); XCTAssertEqual(runs, 0)
        valid = true
        let accepted = MacOSShortcutService(dependencies: .init(load: { ["Focus"] }, run: { _ in valid = false; return .failed("fixture failure") }))
        let failed = await accepted.execute("Focus", valid: { valid })
        XCTAssertEqual(failed, .failed("fixture failure"))
    }
    func testCatalogRefreshAndCancellationIgnoreStaleReplies() async throws {
        let model = MacOSShortcutCatalogModel()
        var pending: CheckedContinuation<[String], Error>?
        let source = SettingsMacOSShortcutCatalog(load: { try await withCheckedThrowingContinuation { pending = $0 } })
        let load = Task { await model.refresh(source) }
        for _ in 0..<100 where pending == nil { await Task.yield() }
        let reply = try XCTUnwrap(pending)
        await model.refresh(.init(load: { ["Fresh"] }), force: true)
        reply.resume(returning: ["Old"]); await load.value
        XCTAssertEqual(model.names, ["Fresh"])
        XCTAssertTrue(model.loaded); XCTAssertNil(model.error)
        model.cancel(); XCTAssertFalse(model.loaded); XCTAssertTrue(model.names.isEmpty)
        await model.refresh(.init(load: { throw CocoaError(.fileReadUnknown) }))
        XCTAssertNotNil(model.error); XCTAssertTrue(model.loaded)
    }
    func testCatalogFailuresKeepProcessReasonsAndNeverPublishPartialLists() async throws {
        for (error, code) in [(CommandProcessRunner.Failure.busy, "process.busy"), (.timedOut, "process.timeout"), (.launch("fixture failure"), "process.launch")] {
            do {
                _ = try await MacOSShortcutService.loadCatalog { throw error }
                XCTFail("Expected catalog failure")
            } catch let failure as ShortcutServiceFailure {
                XCTAssertEqual(failure.outcome.receipt.diagnosticCode, code)
                let model = MacOSShortcutCatalogModel()
                await model.refresh(.init(load: { throw failure }))
                XCTAssertEqual(model.error, failure.errorDescription)
                XCTAssertTrue(model.names.isEmpty)
                let service = MacOSShortcutService(dependencies: .init(load: { throw failure }, run: { _ in XCTFail("Must not run"); return .success }))
                let outcome = await service.execute("Focus", valid: { true })
                XCTAssertEqual(outcome, failure.outcome)
            }
        }
        for (output, code) in [(CommandProcessRunner.Output(status: 9, stdout: "Partial", stderr: "fixture detail", truncated: false), "shortcuts.catalog.exit.9"),
                              (.init(status: 0, stdout: "Partial", stderr: "", truncated: true), "shortcuts.catalog.truncated")] {
            do { _ = try await MacOSShortcutService.loadCatalog { output }; XCTFail("Expected failure") }
            catch let failure as ShortcutServiceFailure { XCTAssertEqual(failure.outcome.receipt.diagnosticCode, code) }
        }
        do { _ = try await MacOSShortcutService.loadCatalog { throw CommandProcessRunner.Failure.cancelled }; XCTFail("Expected cancellation") }
        catch is CancellationError {}
    }

}
