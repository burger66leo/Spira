import XCTest
import ServiceManagement
import SpiraExtensionKit
import Darwin

final class SettingsServiceTests: XCTestCase {
    func testSharedStorePublishesInputLifecycleForMutationAndReload() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConfigurationStore(fileURL: root.appendingPathComponent("config.json"))
        var events: [String] = []
        let observers = [ConfigurationStore.inputWillChange, ConfigurationStore.inputDidChange].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { notification in
                if notification.object as? ConfigurationStore === store { events.append(name.rawValue) }
            }
        }
        defer { observers.forEach(NotificationCenter.default.removeObserver) }
        let before = try store.read()
        _ = try store.configurationEngine.perform([.dialEnabled(profileID: AppProfile.defaultID, enabled: false)], revision: before.revision)
        XCTAssertEqual(events, [ConfigurationStore.inputWillChange.rawValue, ConfigurationStore.inputDidChange.rawValue])
        events.removeAll()
        try store.configurationEngine.reload(expectedDiskRevision: store.recoveryRevision())
        XCTAssertEqual(events, [ConfigurationStore.inputWillChange.rawValue, ConfigurationStore.inputDidChange.rawValue])
    }

    func testInputLifecycleFinalizesAfterStorageFailure() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConfigurationStore(fileURL: root.appendingPathComponent("config.json"))
        let before = try store.read()
        var events: [String] = []
        let engine = ConfigurationEngine(store: store, willPersist: {
            events.append("will")
            // Simulate an external edit between admission and the storage CAS.
            try! Data("invalid external source".utf8).write(to: store.fileURL)
        }, didPersist: { events.append("did") })
        let prepared = try engine.prepare([.dialEnabled(profileID: AppProfile.defaultID, enabled: false)], revision: before.revision)
        XCTAssertThrowsError(try engine.commit(prepared))
        XCTAssertEqual(events, ["will", "did"])
        XCTAssertEqual(try Data(contentsOf: store.fileURL), Data("invalid external source".utf8))
    }

    func testSignedSettingsSemanticPayloadUsesSharedCommitAndRejectsSnapshotBypass() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConfigurationStore(fileURL: root.appendingPathComponent("config.json"))
        try store.commit(.withSampleAppDials, previous: store.snapshot())
        let original = try store.read(); let id = original.configuration.profiles[1].id
        let request = SettingsServiceRequest(.configurationOperations([.disable(profileID: id, edge: .top)], revision: original.revision))
        let decoded = try JSONDecoder().decode(SettingsServiceRequest.self, from: JSONEncoder().encode(request))
        guard case .configurationOperations(let operations, let revision) = decoded.command else { return XCTFail("Wrong Settings operation") }
        let saved = try store.configurationEngine.perform(operations, revision: XCTUnwrap(revision))
        XCTAssertEqual(saved.configuration.profiles[1].gestureMode(for: .top), .disabled)
        XCTAssertEqual(saved.configuration.defaultProfile, original.configuration.defaultProfile)
        XCTAssertThrowsError(try JSONDecoder().decode(SettingsCommand.self, from: Data(#"{"configuration":{}}"#.utf8)))
        XCTAssertThrowsError(try store.configurationEngine.perform([.enable(profileID: id, edge: .top)], revision: original.revision))
        XCTAssertEqual(store.snapshot(), saved.configuration)
        XCTAssertThrowsError(try store.configurationEngine.perform([.inherit(profileID: id, edge: .top)], revision: saved.revision, valid: { false }))
        XCTAssertEqual(store.snapshot(), saved.configuration)
    }

    func testCancellationLinearizesBeforePersistenceAndNeverReversesSuccessfulWrite() throws {
        for checkpoint in ["pending", "writing", "reply"] {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let store = ConfigurationStore(fileURL: root.appendingPathComponent("config.json"))
            let before = try store.read(), gate = ConfigurationCommitGate()
            let engine = ConfigurationEngine(store: store,
                willPersist: { if checkpoint == "writing" { XCTAssertFalse(gate.cancel()) } },
                didPersist: { if checkpoint == "reply" { XCTAssertFalse(gate.cancel()) } })
            let prepared = try engine.prepare([.dialEnabled(profileID: AppProfile.defaultID, enabled: false)], revision: before.revision)
            if checkpoint == "pending" {
                XCTAssertTrue(gate.cancel())
                XCTAssertThrowsError(try engine.commit(prepared, gate: gate))
                XCTAssertEqual(try store.read().revision, before.revision)
            } else {
                let result = try engine.commit(prepared, gate: gate)
                XCTAssertEqual(result.revision, prepared.candidateRevision)
                XCTAssertFalse(result.configuration.defaultProfile.isDialEnabled)
                XCTAssertEqual(ConfigurationStore(fileURL: store.fileURL).snapshot(), prepared.candidate)
            }
        }
    }

    func testRetainedReviewCommitsExactlyAllocatedCandidateAndRejectsReuseOrOtherOwner() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConfigurationStore(fileURL: root.appendingPathComponent("config.json")), owner = "signed-helper/session"
        let before = try store.read(), engine = store.configurationEngine
        let command = GestureConfigurationCommand.applyGesture(reference: AppPackageResources.gestureReference(packageID: "app.spira.windows", gestureID: "split"), destination: .application("com.apple.Safari"), placement: .edge(.top))
        let prepared = try engine.prepare([command], revision: before.revision)
        let review = try engine.retain(prepared, owner: owner)
        XCTAssertThrowsError(try engine.confirm(review.handle, owner: "control/session"))
        let cancelled = ConfigurationCommitGate(); cancelled.cancel()
        XCTAssertThrowsError(try engine.confirm(review.handle, owner: owner, gate: cancelled))
        XCTAssertEqual(store.snapshot(), before.configuration)
        let accepted = try engine.confirm(review.handle, owner: owner)
        XCTAssertEqual(accepted.revision, prepared.candidateRevision)
        XCTAssertEqual(accepted.configuration, prepared.candidate)
        XCTAssertEqual(accepted.configuration.actions.map(\.id), prepared.candidate.actions.map(\.id))
        XCTAssertEqual(accepted.configuration.defaultProfile, before.configuration.defaultProfile)
        XCTAssertThrowsError(try engine.confirm(review.handle, owner: owner))
    }

    func testWriteReceiptReplaysWithoutAllocatingOrPublishingAgainAndChecksOwnerAndHash() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConfigurationStore(fileURL: root.appendingPathComponent("config.json")), engine = store.configurationEngine
        let before = try store.read(), requestID = UUID(), owner = "helper/one"
        var preparations = 0, publications = 0
        let prepare = { () throws -> PreparedConfiguration in
            preparations += 1
            return try engine.prepare([.dialEnabled(profileID: AppProfile.defaultID, enabled: false)], revision: before.revision)
        }
        let write = { (prepared: PreparedConfiguration) throws -> ConfigurationSnapshot in
            publications += 1
            return try engine.commit(prepared)
        }
        let first = try engine.writeRequest(id: requestID, owner: owner, hash: "same-input", prepare: prepare, write: write)
        let replay = try engine.writeRequest(id: requestID, owner: owner, hash: "same-input", prepare: prepare, write: write)
        XCTAssertEqual(first.snapshot.revision, replay.snapshot.revision)
        XCTAssertEqual(preparations, 1); XCTAssertEqual(publications, 1)
        XCTAssertNil(engine.requestStatus(requestID, owner: "helper/other"))
        XCTAssertThrowsError(try engine.writeRequest(id: requestID, owner: owner, hash: "different-input", prepare: prepare, write: write))
        XCTAssertEqual(preparations, 1); XCTAssertEqual(publications, 1)
    }

    func testProjectionFailureHappensBeforePublicationAndIsRetained() throws {
        enum ProjectionFailure: Error { case injected }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConfigurationStore(fileURL: root.appendingPathComponent("config.json")), engine = store.configurationEngine
        let before = try store.read(), id = UUID()
        var publications = 0
        XCTAssertThrowsError(try engine.writeRequest(id: id, owner: "control/test", hash: "input", prepare: {
            try engine.prepare([.dialEnabled(profileID: AppProfile.defaultID, enabled: false)], revision: before.revision)
        }, presentation: { _ in throw ProjectionFailure.injected }, write: {
            publications += 1; return try engine.commit($0)
        }))
        XCTAssertEqual(publications, 0)
        XCTAssertEqual(try store.read().revision, before.revision)
        guard case .completed(.failure)? = engine.requestStatus(id, owner: "control/test") else { return XCTFail("Missing original failure") }
        XCTAssertThrowsError(try engine.replayRequest(id: id, owner: "control/test", hash: "input"))
    }

    func testSettingsFourCarriesAnOriginalWriteQueryAndTypedHistoricalOutcome() throws {
        let originalID = UUID(), request = SettingsServiceRequest(.writeResult(originalID))
        let decoded = try JSONDecoder().decode(SettingsServiceRequest.self, from: JSONEncoder().encode(request))
        guard case .writeResult(let queried) = decoded.command else { return XCTFail("Missing query") }
        XCTAssertEqual(queried, originalID)
        let outcome = ConfigurationWriteOutcome(status: .committed, beforeRevision: "before", committedRevision: "original", resolvedIDs: ["new": "local"])
        let reply = SettingsServiceReply(id: request.id, outcome: outcome)
        let read = try JSONDecoder().decode(SettingsServiceReply.self, from: JSONEncoder().encode(reply))
        XCTAssertEqual(read.outcome?.status, .committed)
        XCTAssertEqual(read.outcome?.committedRevision, "original")
        XCTAssertEqual(read.outcome?.resolvedIDs, ["new": "local"])
        var old = request; old.protocolVersion = 11
        XCTAssertThrowsError(try JSONDecoder().decode(SettingsServiceRequest.self, from: JSONEncoder().encode(old)))
    }

    func testWriteOutcomeQueryIsReadOnlyOwnerBoundAndDoesNotRenewExpiry() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConfigurationStore(fileURL: root.appendingPathComponent("config.json")), engine = store.configurationEngine
        var time = Date(timeIntervalSince1970: 1000)
        engine.now = { time }
        let before = try store.read(), id = UUID(), failed = UUID()
        _ = try engine.writeRequest(id: id, owner: "helper", hash: "change", prepare: {
            XCTAssertEqual(engine.outcome(id, owner: "helper").status, .inProgress)
            return try engine.prepare([.dialEnabled(profileID: AppProfile.defaultID, enabled: false)], revision: before.revision)
        }, write: { try engine.commit($0) })
        let committed = try store.read()
        XCTAssertEqual(engine.outcome(id, owner: "helper").status, .committed)
        XCTAssertEqual(engine.outcome(id, owner: "other").status, .unavailable)
        XCTAssertThrowsError(try engine.writeRequest(id: failed, owner: "helper", hash: "reject", prepare: {
            throw ConfigurationControlDiagnostic(code: "restricted_destination", message: "Wrong App")
        }, write: { try engine.commit($0) }))
        XCTAssertEqual(engine.outcome(failed, owner: "helper").diagnostic?.code, "restricted_destination")
        time.addTimeInterval(1799)
        XCTAssertEqual(engine.outcome(id, owner: "helper").committedRevision, committed.revision)
        XCTAssertEqual(try store.read().revision, committed.revision)
        time.addTimeInterval(1)
        XCTAssertEqual(engine.outcome(id, owner: "helper").status, .unavailable)
        XCTAssertEqual(engine.outcome(failed, owner: "helper").status, .unavailable)
    }

    func testReceiptCapacityRejectsBeforePreparationAndExpiresWithoutAHistoryLedger() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConfigurationStore(fileURL: root.appendingPathComponent("config.json")), engine = store.configurationEngine
        var time = Date(timeIntervalSince1970: 1000)
        engine.now = { time }
        let prepared = try ConfigurationPlanner.prepared(store.snapshot(), previous: store.snapshot())
        var firstID: UUID?
        for _ in 0..<256 {
            let id = UUID(); if firstID == nil { firstID = id }
            _ = try engine.writeRequest(id: id, owner: "test", hash: "noop", prepare: { prepared }, write: { try engine.commit($0) })
        }
        let held = try engine.retain(prepared, owner: "test")
        var preparedAgain = false
        XCTAssertThrowsError(try engine.writeRequest(id: UUID(), owner: "test", hash: "new", prepare: {
            preparedAgain = true; return prepared
        }, write: { try engine.commit($0) }))
        XCTAssertFalse(preparedAgain)
        XCTAssertNotNil(engine.review(held.handle, owner: "test"))
        XCTAssertNotNil(engine.requestStatus(firstID!, owner: "test"))
        time.addTimeInterval(1800)
        XCTAssertNil(engine.requestStatus(firstID!, owner: "test"))
        _ = try engine.writeRequest(id: UUID(), owner: "test", hash: "new", prepare: { prepared }, write: { try engine.commit($0) })
    }

    func testReviewsHaveOwnerAndHostCapacityWithoutRenewalOnQuery() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConfigurationStore(fileURL: root.appendingPathComponent("config.json")), engine = store.configurationEngine
        var time = Date(timeIntervalSince1970: 1000)
        engine.now = { time }
        let prepared = try ConfigurationPlanner.prepared(store.snapshot(), previous: store.snapshot())
        var handles: [UUID] = []
        for owner in ["a", "b"] { for _ in 0..<16 { handles.append(try engine.retain(prepared, owner: owner).handle) } }
        XCTAssertThrowsError(try engine.retain(prepared, owner: "a"))
        XCTAssertThrowsError(try engine.retain(prepared, owner: "c"))
        time.addTimeInterval(599)
        XCTAssertNotNil(engine.review(handles[0], owner: "a"))
        XCTAssertNil(engine.review(handles[0], owner: "b"))
        time.addTimeInterval(1)
        XCTAssertNil(engine.review(handles[0], owner: "a"))
        XCTAssertNoThrow(try engine.retain(prepared, owner: "c"))
        XCTAssertEqual(store.snapshot(), prepared.previous)
    }

    func testReplayableSettingsAdmissionPreservesTheOriginalCancelGateUntilAllRepliesFinish() {
        let admission = SettingsRequestAdmission(), id = UUID()
        XCTAssertTrue(admission.register(id, replayable: true))
        let gate = admission.gate(id)
        XCTAssertTrue(admission.register(id, replayable: true))
        XCTAssertTrue(gate === admission.gate(id))
        admission.complete(id)
        XCTAssertNotNil(admission.gate(id))
        XCTAssertTrue(admission.cancel(id))
        XCTAssertFalse(admission.valid(id))
        admission.complete(id)
        XCTAssertNil(admission.gate(id))
    }

    func testSocketRoundTripHandlesLargeFramedRepliesAndChecksPeerPID() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("st-" + String(UUID().uuidString.prefix(8)))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: root) }
        let holder = PeerHolder()
        let endpoint = root.appendingPathComponent("s")
        let listener = try SettingsSocketListener(url: endpoint) { peer in
            holder.add(peer)
            peer.onMessage = { kind, data in
                guard kind == .request, let request = try? JSONDecoder().decode(SettingsServiceRequest.self, from: data) else { return }
                let response = SettingsServiceReply(id: request.id, failure: String(repeating: "x", count: 500_000))
                try? peer.send(.reply, JSONEncoder().encode(response))
            }
            peer.resume()
        }
        defer { listener.stop(); holder.stop() }
        XCTAssertThrowsError(try SettingsSocketPeer.connect(endpoint, expectedPID: getpid() + 1))
        let client = try SettingsServiceConnection(endpoint: endpoint, expectedOwnerPID: getpid())
        client.connection.resume()
        defer { client.connection.invalidate() }
        let request = SettingsServiceRequest(.snapshot(revision: nil))
        let reply = try await client.send(request)
        XCTAssertEqual(reply.id, request.id)
        XCTAssertEqual(reply.failure?.count, 500_000)
    }
    func testSocketDisconnectUnblocksAWaitingCallWithoutWaitingForItsDeadline() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("st-" + String(UUID().uuidString.prefix(8)))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let holder = PeerHolder(), endpoint = root.appendingPathComponent("s")
        let listener = try SettingsSocketListener(url: endpoint) { peer in
            holder.add(peer); peer.onMessage = { _, _ in peer.invalidate() }; peer.resume()
        }
        defer { listener.stop(); holder.stop() }
        let client = try SettingsServiceConnection(endpoint: endpoint, expectedOwnerPID: getpid())
        client.connection.resume()
        let start = ProcessInfo.processInfo.systemUptime
        do { _ = try await client.send(.init(.snapshot(revision: nil))); XCTFail("Disconnected call succeeded") } catch { }
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 2)
    }
    func testLatestFramesNeverQueueHistoryBehindAnUnacknowledgedBatch() {
        let frames = SettingsLatestFrames(), token = UUID()
        XCTAssertTrue(frames.register(token))
        frames.offer(.init(time: 1), token: token)
        XCTAssertEqual(frames.take().first?.snapshot.time, 1)
        for time in 2...1000 { frames.offer(.init(time: Double(time)), token: token) }
        XCTAssertTrue(frames.take().isEmpty)
        frames.acknowledge()
        let latest = frames.take()
        XCTAssertEqual(latest.count, 1)
        XCTAssertEqual(latest.first?.snapshot.time, 1000)
    }
    func testSubscriptionLimitAndCancellationDropQueuedFrames() {
        let frames = SettingsLatestFrames()
        let tokens = (0..<8).map { _ in UUID() }
        tokens.forEach { XCTAssertTrue(frames.register($0)) }
        XCTAssertFalse(frames.register(UUID()))
        XCTAssertFalse(frames.register(tokens[0]))
        frames.offer(.init(time: 1), token: tokens[0])
        frames.remove(tokens[0]); frames.offer(.init(time: 2), token: tokens[0])
        XCTAssertTrue(frames.take().isEmpty)
        XCTAssertTrue(frames.register(UUID()))
        frames.clear()
        XCTAssertTrue(frames.register(tokens[0]))
        frames.offer(.init(time: 3), token: tokens[0])
        XCTAssertEqual(frames.take().first?.snapshot.time, 3)
    }
    func testConcurrentOffersRemainOneLatestSlot() {
        let frames = SettingsLatestFrames(), token = UUID()
        XCTAssertTrue(frames.register(token))
        DispatchQueue.concurrentPerform(iterations: 1000) { frames.offer(.init(time: Double($0)), token: token) }
        XCTAssertEqual(frames.take().count, 1)
    }
    func testCorruptConfigurationIsVisibleToSettingsAndAutomationStaysClosed() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("config.json")
        try Data("{corrupt".utf8).write(to: file)
        let store = ConfigurationStore(fileURL: file), service = GestureConfigurationTestHarness(store: store)
        XCTAssertNotNil(store.loadError)
        XCTAssertFalse(service.handle(.init(operation: .read)).success)
        let settings = try store.read()
        XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: settings.data), store.snapshot())
        XCTAssertEqual(try Data(contentsOf: file), Data("{corrupt".utf8))
    }
    @MainActor func testCancellationSuspendsMainActorAndDiscardsLateReply() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let holder = PeerHolder(), endpoint = root.appendingPathComponent("socket")
        let received = expectation(description: "request admitted"), cancelled = expectation(description: "cancel delivered")
        let request = SettingsServiceRequest(.snapshot(revision: nil))
        let listener = try SettingsSocketListener(url: endpoint) { peer in
            holder.add(peer)
            peer.onMessage = { kind, data in
                if kind == .cancel {
                    let late = SettingsServiceReply(id: request.id, failure: "late")
                    try? peer.send(.reply, JSONEncoder().encode(late)); cancelled.fulfill()
                } else if kind == .request, let next = try? JSONDecoder().decode(SettingsServiceRequest.self, from: data) {
                    if next.id == request.id { received.fulfill() }
                    else { try? peer.send(.reply, JSONEncoder().encode(SettingsServiceReply(id: next.id, failure: "current"))) }
                }
            }
            peer.resume()
        }
        defer { listener.stop(); holder.stop() }
        let client = try SettingsServiceConnection(endpoint: endpoint, expectedOwnerPID: getpid())
        client.connection.resume(); defer { client.close() }
        let pending = Task { try await client.send(request) }
        await fulfillment(of: [received], timeout: 2)
        var mainActorTicked = false
        let tick = Task { @MainActor in mainActorTicked = true }
        await tick.value
        XCTAssertTrue(mainActorTicked)
        pending.cancel()
        do { _ = try await pending.value; XCTFail("Cancellation succeeded") }
        catch { XCTAssertTrue(error is CancellationError) }
        await fulfillment(of: [cancelled], timeout: 2)
        XCTAssertEqual(client.pendingCallCount, 0)
        let next = SettingsServiceRequest(.update(.automatic(true)))
        let reply = try await client.send(next)
        XCTAssertEqual(reply.id, next.id); XCTAssertEqual(reply.failure, "current")
    }
    func testDeadlineAndCloseReleaseEverySuspendedCall() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let holder = PeerHolder(), endpoint = root.appendingPathComponent("socket")
        let listener = try SettingsSocketListener(url: endpoint) { peer in holder.add(peer); peer.resume() }
        defer { listener.stop(); holder.stop() }
        let client = try SettingsServiceConnection(endpoint: endpoint, expectedOwnerPID: getpid())
        client.connection.resume(); defer { client.close() }
        var short = SettingsServiceRequest(.snapshot(revision: nil))
        short.deadline = Date().addingTimeInterval(0.05)
        do { _ = try await client.send(short); XCTFail("Expired call succeeded") } catch { }
        XCTAssertEqual(client.pendingCallCount, 0)
        let calls = (0..<32).map { _ in Task { try await client.send(.init(.snapshot(revision: nil))) } }
        for _ in 0..<200 where client.pendingCallCount < 32 { try await Task.sleep(nanoseconds: 1_000_000) }
        XCTAssertEqual(client.pendingCallCount, 32)
        do { _ = try await client.send(.init(.update(.check))); XCTFail("Admission limit ignored") } catch { }
        client.close(); client.close()
        for task in calls { do { _ = try await task.value; XCTFail("Closed call succeeded") } catch { } }
        XCTAssertEqual(client.pendingCallCount, 0)
        do { _ = try await client.send(.init(.update(.check))); XCTFail("Closed transport admitted a request") } catch { }
    }
    func testReplyDeadlineIsCheckedEvenBeforeTimeoutTaskRuns() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("st-" + String(UUID().uuidString.prefix(8)))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let clock = IPCReplyClock(), holder = PeerHolder(), endpoint = root.appendingPathComponent("s")
        let received = expectation(description: "reply received after logical deadline")
        let listener = try SettingsSocketListener(url: endpoint) { peer in
            holder.add(peer)
            peer.onMessage = { kind, data in
                guard kind == .request, let request = try? JSONDecoder().decode(SettingsServiceRequest.self, from: data) else { return }
                clock.advance(to: request.deadline.addingTimeInterval(1))
                try? peer.send(.reply, JSONEncoder().encode(SettingsServiceReply(id: request.id, failure: "expired")))
                received.fulfill()
            }
            peer.resume()
        }
        defer { listener.stop(); holder.stop() }
        let client = try SettingsServiceConnection(endpoint: endpoint, expectedOwnerPID: getpid(), now: { clock.now })
        client.connection.resume(); defer { client.close() }
        let start = ProcessInfo.processInfo.systemUptime
        do { _ = try await client.send(.init(.update(.check))); XCTFail("Expired reply accepted before the ten-second timer") }
        catch { XCTAssertTrue(error is SettingsConnectionError) }
        await fulfillment(of: [received], timeout: 2)
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 2)
        XCTAssertEqual(client.pendingCallCount, 0)
    }
    func testAdmissionCancellationBeforeActorHopAndAfterCompletionNeedsNoHistory() {
        let admission = SettingsRequestAdmission(), queued = UUID()
        XCTAssertTrue(admission.register(queued))
        XCTAssertTrue(admission.cancel(queued))
        XCTAssertFalse(admission.valid(queued))
        admission.complete(queued)
        // More than the former 32 tombstones: late/duplicate cancels never exhaust admission.
        for _ in 0..<1000 {
            let id = UUID()
            XCTAssertTrue(admission.register(id))
            admission.complete(id)
            XCTAssertFalse(admission.cancel(id))
            XCTAssertFalse(admission.cancel(id))
        }
        let active = (0..<32).map { _ in UUID() }
        active.forEach { XCTAssertTrue(admission.register($0)) }
        XCTAssertFalse(admission.register(UUID()))
        XCTAssertFalse(admission.register(active[0]))
        admission.clear()
        active.forEach { XCTAssertFalse(admission.valid($0)) }
        XCTAssertTrue(admission.register(UUID()))
    }
    @MainActor func testCommandQueuePreservesFIFOAcrossSuspensionAndSeparatesSlowLanes() async {
        let queue = SettingsCommandQueue(), gate = IPCCommandGate()
        let started = expectation(description: "first state command started")
        let finished = expectation(description: "state FIFO completed"), shortcut = expectation(description: "independent shortcut lane")
        var order: [Int] = []
        queue.enqueue(UUID(), command: .update(.check), deadline: Date().addingTimeInterval(10), operation: {
            order.append(1); started.fulfill(); await gate.wait(); order.append(2)
        }, rejected: { _ in XCTFail("First rejected") })
        queue.enqueue(UUID(), command: .preference(.showDock, .boolean(true)), deadline: Date().addingTimeInterval(10), operation: {
            order.append(3); finished.fulfill()
        }, rejected: { _ in XCTFail("Second rejected") })
        queue.enqueue(UUID(), command: .shortcutTest(.init(keyCode: 48, modifiers: [.control], display: "⌃⇥")), deadline: Date().addingTimeInterval(10), operation: { shortcut.fulfill() }, rejected: { _ in XCTFail("Shortcut rejected") })
        await fulfillment(of: [started, shortcut], timeout: 2)
        XCTAssertEqual(order, [1])
        gate.release()
        await fulfillment(of: [finished], timeout: 2)
        XCTAssertEqual(order, [1, 2, 3]); queue.close()
    }
    @MainActor func testCommandQueueCancellationAndCloseNeverReplayQueuedWork() async {
        let queue = SettingsCommandQueue(), gate = IPCCommandGate(), first = UUID(), second = UUID()
        let started = expectation(description: "running"), rejected = expectation(description: "queued cancellation")
        let closed = expectation(description: "close rejects queued"), completed = expectation(description: "running cancelled")
        queue.enqueue(first, command: .update(.check), deadline: Date().addingTimeInterval(10), operation: {
            started.fulfill(); await gate.wait(); XCTAssertTrue(Task.isCancelled); completed.fulfill()
        }, rejected: { _ in XCTFail("Running rejected") })
        queue.enqueue(second, command: .update(.check), deadline: Date().addingTimeInterval(10), operation: { XCTFail("Cancelled work ran") }, rejected: {
            XCTAssertTrue($0 is CancellationError); rejected.fulfill()
        })
        await fulfillment(of: [started], timeout: 2)
        queue.cancel(second)
        await fulfillment(of: [rejected], timeout: 2)
        queue.enqueue(UUID(), command: .update(.check), deadline: Date().addingTimeInterval(10), operation: { XCTFail("Closed work ran") }, rejected: { _ in closed.fulfill() })
        queue.close(); queue.close(); gate.release()
        await fulfillment(of: [closed, completed], timeout: 2)
        var denied = false
        queue.enqueue(UUID(), command: .update(.check), deadline: Date().addingTimeInterval(10), operation: { XCTFail("Closed queue reopened") }, rejected: { _ in denied = true })
        XCTAssertTrue(denied)
    }
    @MainActor func testQueuedDeadlineAndAdmissionLimitDoNotWaitForRunningCommand() async {
        let queue = SettingsCommandQueue(), gate = IPCCommandGate()
        let started = expectation(description: "held command"), expired = expectation(description: "queued deadline")
        let completed = expectation(description: "running completed")
        queue.enqueue(UUID(), command: .shortcutTest(.init(keyCode: 48, modifiers: [.control], display: "⌃⇥")), deadline: Date().addingTimeInterval(10), operation: {
            started.fulfill(); await gate.wait(); completed.fulfill()
        }, rejected: { _ in XCTFail("Held command rejected") })
        await fulfillment(of: [started], timeout: 2)
        queue.enqueue(UUID(), command: .shortcutTest(.init(keyCode: 48, modifiers: [.control], display: "⌃⇥")), deadline: Date().addingTimeInterval(0.02), operation: {
            XCTFail("Expired queued command executed")
        }, rejected: { XCTAssertTrue($0 is SettingsConnectionError); expired.fulfill() })
        await fulfillment(of: [expired], timeout: 2)
        var cancellations = 0
        for _ in 0..<31 {
            queue.enqueue(UUID(), command: .shortcutTest(.init(keyCode: 48, modifiers: [.control], display: "⌃⇥")), deadline: Date().addingTimeInterval(10), operation: {
                XCTFail("Closed queued command executed")
            }, rejected: { XCTAssertTrue($0 is CancellationError); cancellations += 1 })
        }
        var denied = false
        queue.enqueue(UUID(), command: .shortcutTest(.init(keyCode: 48, modifiers: [.control], display: "⌃⇥")), deadline: Date().addingTimeInterval(10), operation: {
            XCTFail("Over capacity command executed")
        }, rejected: { XCTAssertTrue($0 is SettingsConnectionError); denied = true })
        XCTAssertTrue(denied)
        queue.close(); gate.release()
        await fulfillment(of: [completed], timeout: 2)
        XCTAssertEqual(cancellations, 31)
    }
    @MainActor func testCallerCancellationIsVisibleBeforeActorCleanupRuns() async {
        let cancellation = SettingsCommandCancellation(), cleanup = expectation(description: "actor cleanup")
        var actorCleaned = false
        DispatchQueue.global().sync {
            cancellation.cancel()
            Task { @MainActor in actorCleaned = true; cleanup.fulfill() }
        }
        XCTAssertTrue(cancellation.isCancelled)
        XCTAssertFalse(actorCleaned)
        await fulfillment(of: [cleanup], timeout: 2)
        XCTAssertTrue(actorCleaned)
    }
    func testLegacyActivationAndTrialIPCIsRejected() throws {
        for command in [#"{"activate":{"_0":"fixture"}}"#, #"{"refresh":{}}"#, #"{"startTrial":{}}"#, #"{"purchase":{}}"#] {
            let payload = #"{"license":{"_0":\#(command)}}"#
            XCTAssertThrowsError(try JSONDecoder().decode(SettingsCommand.self, from: Data(payload.utf8)))
        }
    }
    func testRetiredDiagnosticCommandsAreRejected() throws {
        for payload in [#"{"testbed":{"_0":{"stop":{}}}}"#, #"{"trace":{"_0":{"stop":{}}}}"#] {
            XCTAssertThrowsError(try JSONDecoder().decode(SettingsCommand.self, from: Data(payload.utf8)))
        }
    }
    func testMissingMainAppRecordAllowsFirstLoginRegistration() {
        XCTAssertEqual(SettingsLoginItemStatus(mainAppStatus: .notFound), .disabled)
        XCTAssertEqual(SettingsLoginItemStatus(mainAppStatus: .notRegistered), .disabled)
        XCTAssertEqual(SettingsLoginItemStatus(mainAppStatus: .enabled), .enabled)
        XCTAssertEqual(SettingsLoginItemStatus(mainAppStatus: .requiresApproval), .requiresApproval)
        XCTAssertEqual(SettingsLoginItemStatus(mainAppStatus: nil), .unavailable)
    }

    func testTypedPayloadsRequireValuesAndRejectOperationBag() throws {
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        for command: SettingsCommand in [
            .update(.automatic(true)), .preference(.showMenuBar, .boolean(false)),
            .loginItem(.setEnabled(true)), .loginItem(.setEnabled(false)), .loginItem(.openSystemSettings)
        ] {
            let request = SettingsServiceRequest(command), data = try encoder.encode(request)
            XCTAssertEqual(try encoder.encode(JSONDecoder().decode(SettingsServiceRequest.self, from: data)), data)
        }
        for data in [#"{"automatic":{}}"#, #"{"bogus":{}}"#] {
            XCTAssertThrowsError(try JSONDecoder().decode(SettingsUpdateCommand.self, from: Data(data.utf8)))
        }
        XCTAssertThrowsError(try JSONDecoder().decode(SettingsLoginItemCommand.self, from: Data(#"{"setEnabled":{}}"#.utf8)))
    }
    func testRequestsRejectRetiredOperationBagAndReadinessIsTyped() throws {
        for command: ReadinessCommand in [.refresh, .requestAccessibility, .requestInputMonitoring, .reconnect, .finish, .quit] {
            let request = SettingsServiceRequest(.readiness(command))
            let decoded = try JSONDecoder().decode(SettingsServiceRequest.self, from: JSONEncoder().encode(request))
            guard case .readiness(let value) = decoded.command else { return XCTFail("Wrong command") }
            XCTAssertEqual(value, command)
        }
        XCTAssertThrowsError(try JSONDecoder().decode(SettingsServiceRequest.self,
            from: Data(#"{"operation":"update","action":"automatic","flag":true}"#.utf8)))
        XCTAssertThrowsError(try JSONDecoder().decode(ReadinessCommand.self, from: Data(#"{"prepare":{}}"#.utf8)))
        XCTAssertThrowsError(try JSONDecoder().decode(ReadinessCommand.self, from: Data(#"{"browseWorkspace":{}}"#.utf8)))
    }

    @MainActor func testReadinessMirrorDoesNotGrantExecutionOrInventTouchConfirmation() {
        var actions: [ReadinessCommand] = []
        let coordinator = ReadinessMirror(dependencies: .init(), send: { actions.append($0) })
        let snapshot = SettingsEntrySnapshot(route: "onboarding", recoveryPresented: false,
            status: .init(), kind: .firstRun, step: .verification, touchConfirmed: false)
        coordinator.receivePresentation(snapshot)
        XCTAssertFalse(coordinator.onboarding.canAdvance)
        XCTAssertFalse(coordinator.finish())
        coordinator.onboarding.advance()
        XCTAssertEqual(actions, [.finish, .advance])
        XCTAssertEqual(coordinator.route, .onboarding)
    }
}

private final class PeerHolder {
    private let lock = NSLock()
    private var peers: [SettingsSocketPeer] = []
    func add(_ peer: SettingsSocketPeer) { lock.lock(); peers.append(peer); lock.unlock() }
    func stop() { lock.lock(); let values = peers; peers = []; lock.unlock(); values.forEach { $0.onMessage = nil; $0.invalidate() } }
}

private final class IPCReplyClock {
    private let lock = NSLock()
    private var value = Date()
    var now: Date { lock.lock(); defer { lock.unlock() }; return value }
    func advance(to value: Date) { lock.lock(); self.value = value; lock.unlock() }
}
@MainActor private final class IPCCommandGate {
    private var continuation: CheckedContinuation<Void, Never>?
    func wait() async { await withCheckedContinuation { continuation = $0 } }
    func release() { continuation?.resume(); continuation = nil }
}


extension SettingsServiceTests {
    func testSettingsCarriesIndependentHostAndHelperIdentitiesWithoutCheckoutFallback() throws {
        let request = SettingsServiceRequest(.snapshot(revision: nil))
        let decoded = try JSONDecoder().decode(SettingsServiceRequest.self, from: JSONEncoder().encode(request))
        XCTAssertEqual(decoded.helperIdentity, request.helperIdentity)
        XCTAssertEqual(InstalledBuildIdentity.current(bundle: Bundle(for: Self.self)), .unavailable)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
        XCTAssertEqual((object["helperIdentity"] as? [String: Any])?["status"] as? String, "unavailable")
    }
}


extension SettingsServiceTests {
    func testEmbeddedIdentityUsesTheSuppliedBundleAndRejectsInvalidMetadata() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("bundle")
        defer { try? FileManager.default.removeItem(at: root) }
        let resources = root.appendingPathComponent("Contents/Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        let plist = try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "fixture.identity", "CFBundlePackageType": "BNDL"], format: .xml, options: 0)
        try plist.write(to: root.appendingPathComponent("Contents/Info.plist"))
        let value = InstalledBuildIdentity(status: .available, schemaVersion: 1, sourceRevision: String(repeating: "a", count: 40),
            sourceContentSHA256: String(repeating: "b", count: 64), dirty: false, target: "Fixture", version: "27", build: "9")
        let file = resources.appendingPathComponent("SpiraBuildIdentity.json")
        try JSONEncoder().encode(value).write(to: file)
        let bundle = try XCTUnwrap(Bundle(url: root))
        XCTAssertEqual(InstalledBuildIdentity.current(bundle: bundle), value)
        var invalid = value; invalid.sourceContentSHA256 = "invalid"
        try JSONEncoder().encode(invalid).write(to: file)
        XCTAssertEqual(InstalledBuildIdentity.current(bundle: bundle), .unavailable)
    }
}
