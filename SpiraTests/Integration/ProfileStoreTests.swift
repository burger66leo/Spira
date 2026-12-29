import XCTest
import SpiraExtensionKit

final class ProfileStoreTests: XCTestCase {
    func testFrozenSchema7RejectsWritesAndExplicitRebuildPreservesOriginal() throws {
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let fixture = repository.appendingPathComponent("SpiraTests/Fixtures/Configuration/schema-7-package-15-prepublic.json")
        let original = try Data(contentsOf: fixture)
        XCTAssertThrowsError(try JSONDecoder().decode(SpiraConfiguration.self, from: original))
        let (root, initial) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: root) }
        try original.write(to: initial.fileURL)
        let store = ConfigurationStore(fileURL: initial.fileURL)
        XCTAssertNotNil(store.loadError)
        XCTAssertThrowsError(try store.commit(.demo, previous: store.snapshot()))
        XCTAssertEqual(try Data(contentsOf: store.fileURL), original)
        let token = try store.recoveryRevision()
        try store.recover(.demo, expectedDiskRevision: token)
        let backups = try FileManager.default.contentsOfDirectory(at: store.recoveryBackupDirectory, includingPropertiesForKeys: nil)
        let raw = try XCTUnwrap(backups.first { ConfigurationRecovery.isRawCandidate($0) })
        XCTAssertEqual(try Data(contentsOf: raw), original)
        XCTAssertEqual(ConfigurationStore(fileURL: store.fileURL).snapshot(), .demo)
        XCTAssertEqual(try Data(contentsOf: fixture), original)
    }

    func testFrozenPrepublicConfigurationIsRejectedWithoutRewrite() throws {
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let bytes = try Data(contentsOf: repository.appendingPathComponent("SpiraTests/Fixtures/Configuration/schema-2-package-11-prepublic.json"))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("config.json")
        try bytes.write(to: file)
        let store = ConfigurationStore(fileURL: file)
        XCTAssertNotNil(store.loadError)
        let original = store.snapshot()
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        var edited = original
        edited.profiles[0].isEnabled.toggle()
        XCTAssertThrowsError(try store.commit(edited, previous: original))
        XCTAssertEqual(try Data(contentsOf: file), bytes)
    }

    func testPreviousSchemaWithLegacyReferencesAndFormatTwelveSourceIsPreservedOnRebuild() throws {
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let bytes = try Data(contentsOf: repository.appendingPathComponent("SpiraTests/Fixtures/Configuration/schema-3-package-12-prepublic.json"))
        let (root, initial) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: root) }
        try bytes.write(to: initial.fileURL)
        let store = ConfigurationStore(fileURL: initial.fileURL)
        XCTAssertNotNil(store.loadError)
        XCTAssertEqual(try Data(contentsOf: store.fileURL), bytes)
        XCTAssertThrowsError(try store.commit(.demo, previous: store.snapshot()))
        let token = try store.recoveryRevision()
        try store.recover(.demo, expectedDiskRevision: token)
        let copies = try FileManager.default.contentsOfDirectory(at: store.recoveryBackupDirectory, includingPropertiesForKeys: nil)
        let raw = try XCTUnwrap(copies.first { ConfigurationRecovery.isRawCandidate($0) })
        XCTAssertEqual(try Data(contentsOf: raw), bytes)
        XCTAssertEqual(ConfigurationStore(fileURL: store.fileURL).snapshot(), .demo)
    }

    func testRejectedDiskConfigurationIsPreservedWithoutMigrationOrBackup() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("config.json")
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(SpiraConfiguration.demo)) as? [String: Any])
        object["schemaVersion"] = 17
        let bytes = try JSONSerialization.data(withJSONObject: object)
        try bytes.write(to: url)
        for _ in 0..<2 {
            let store = ConfigurationStore(fileURL: url)
            XCTAssertNotNil(store.loadError)
            XCTAssertEqual(try Data(contentsOf: url), bytes)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["config.json"])
        }
    }

    func testBlockedAncestorIsNotTreatedAsMissingConfiguration() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let blocker = root.appendingPathComponent("blocked")
        let original = Data("preserve this file".utf8)
        try original.write(to: blocker)
        let destination = blocker.appendingPathComponent("config.json")
        let store = ConfigurationStore(fileURL: destination)
        XCTAssertNotNil(store.loadError)
        XCTAssertEqual(store.snapshot(), .demo)
        XCTAssertEqual(try Data(contentsOf: blocker), original)
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
        try FileManager.default.removeItem(at: blocker)
        XCTAssertThrowsError(try store.commit(store.snapshot(), previous: store.snapshot()))
        XCTAssertNotNil(store.loadError)
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
    }

    func testStorePersistsJSONAndPreservesCorruptFile() throws {
        let (root, store) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: root) }
        var config = store.snapshot()
        config.profiles[0].isEnabled = false
        try store.commit(config, previous: store.snapshot())
        XCTAssertEqual(ConfigurationStore(fileURL: store.fileURL).snapshot(), config)
        try Data("invalid json".utf8).write(to: store.fileURL)
        XCTAssertNotNil(ConfigurationStore(fileURL: store.fileURL).loadError)
        XCTAssertEqual(try Data(contentsOf: store.fileURL), Data("invalid json".utf8))
    }

    func testStaleCommitPreservesMemoryDiskAndSnapshotRevision() throws {
        let (root, store) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let original = try store.read()
        var next = original.configuration; next.profiles[0].isEnabled.toggle()
        try store.commit(next, previous: original.configuration)
        let accepted = try store.read()
        let disk = try Data(contentsOf: store.fileURL)
        XCTAssertNotEqual(accepted.revision, original.revision)
        XCTAssertEqual(accepted.configuration, next)
        XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: accepted.data), next)
        XCTAssertThrowsError(try store.commit(original.configuration, previous: original.configuration)) { error in
            guard case ConfigurationStorageError.conflict = error else { return XCTFail("Expected storage conflict") }
        }
        XCTAssertEqual(store.snapshot(), next)
        XCTAssertEqual(try store.read().revision, accepted.revision)
        XCTAssertEqual(try Data(contentsOf: store.fileURL), disk)
    }

    func testLoadAndSaveErrorsAreTypedAndFailedSaveDoesNotPublishCandidate() throws {
        let (root, store) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let original = store.snapshot()
        try FileManager.default.removeItem(at: store.fileURL)
        try FileManager.default.createDirectory(at: store.fileURL, withIntermediateDirectories: false)
        var next = original; next.profiles[0].isEnabled.toggle()
        XCTAssertThrowsError(try store.commit(next, previous: original)) { error in
            guard case ConfigurationStorageError.saveFailed = error else { return XCTFail("Expected storage save failure") }
        }
        XCTAssertEqual(store.snapshot(), original)
        let rejected = try ConfigurationStore(fileURL: store.fileURL).read()
        guard case .loadFailed? = rejected.loadError else { return XCTFail("Expected typed load error") }
        XCTAssertEqual(rejected.configuration, .demo)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL.path))
    }

    func testFailedLoadsCannotBeOverwrittenByOrdinaryEdits() throws {
        for data in [Data("broken".utf8), Data("{\"schemaVersion\":999}".utf8)] {
            let (root, original) = temporaryStore()
            defer { try? FileManager.default.removeItem(at: root) }
            try data.write(to: original.fileURL)
            let store = ConfigurationStore(fileURL: original.fileURL)
            var candidate = store.snapshot(); candidate.profiles[0].isEnabled.toggle()
            XCTAssertThrowsError(try store.commit(candidate, previous: store.snapshot())) { error in
                guard case ConfigurationStorageError.loadFailed = error else { return XCTFail("Expected load failure") }
            }
            XCTAssertEqual(try Data(contentsOf: store.fileURL), data)
            XCTAssertNotNil(store.loadError)
        }
    }

    func testExternalEditsAndDeletionConflictEvenWhenMemoryMatches() throws {
        let (root, store) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let original = store.snapshot()
        let changed = Data("external edit".utf8)
        try changed.write(to: store.fileURL)
        XCTAssertThrowsError(try store.commit(original, previous: original)) { error in
            guard case ConfigurationStorageError.conflict = error else { return XCTFail("Expected disk conflict") }
        }
        XCTAssertEqual(try Data(contentsOf: store.fileURL), changed)
        try FileManager.default.removeItem(at: store.fileURL)
        XCTAssertThrowsError(try store.commit(original, previous: original))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))
    }

    func testExternalChangeRequiresExplicitReloadAndRecoversWithoutOverwriting() throws {
        let (root, store) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let previous = store.snapshot()
        var external = previous; external.profiles[0].isEnabled.toggle()
        let bytes = try JSONEncoder().encode(external)
        try bytes.write(to: store.fileURL)
        XCTAssertThrowsError(try store.commit(previous, previous: previous))
        guard case .externalChange? = store.loadError else { return XCTFail("Expected external-change recovery state") }
        XCTAssertThrowsError(try store.commit(previous, previous: previous))
        XCTAssertEqual(try Data(contentsOf: store.fileURL), bytes)
        try store.reload()
        XCTAssertNil(store.loadError)
        XCTAssertEqual(store.snapshot(), external)
        var next = external; next.profiles[0].isEnabled.toggle()
        try store.commit(next, previous: external)
    }

    func testSuccessfulChangesRetainFivePrivateExactBackupsAndNoOpDoesNotRotate() throws {
        let (root, store) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("config.json.backups")
        let originalBytes = try Data(contentsOf: store.fileURL)
        var candidate = store.snapshot(); candidate.profiles[0].isEnabled.toggle()
        try store.commit(candidate, previous: store.snapshot())
        var files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.count, 1)
        XCTAssertEqual(try Data(contentsOf: files[0]), originalBytes)
        for url in files + [store.fileURL] {
            let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber
            XCTAssertEqual(permissions?.intValue, 0o600)
        }
        try store.commit(candidate, previous: candidate)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, 1)
        for _ in 0..<7 {
            let previous = store.snapshot(); candidate = previous; candidate.profiles[0].isEnabled.toggle()
            try store.commit(candidate, previous: previous)
        }
        files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.count, 5)
    }

    func testBackupFailurePreservesDiskAndMemory() throws {
        let (root, store) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let previous = store.snapshot(), bytes = try Data(contentsOf: store.fileURL)
        try Data("block backup directory".utf8).write(to: root.appendingPathComponent("config.json.backups"))
        var candidate = previous; candidate.profiles[0].isEnabled.toggle()
        XCTAssertThrowsError(try store.commit(candidate, previous: previous))
        XCTAssertEqual(store.snapshot(), previous)
        XCTAssertEqual(try Data(contentsOf: store.fileURL), bytes)
    }

    func testExplicitRecoveryPreservesCorruptBytesAndRequiresCurrentDiskToken() throws {
        let (root, original) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let corrupt = Data("{broken source}".utf8)
        try corrupt.write(to: original.fileURL)
        let store = ConfigurationStore(fileURL: original.fileURL)
        let token = try store.recoveryRevision()
        try Data("newer external source".utf8).write(to: store.fileURL)
        XCTAssertThrowsError(try store.recover(.demo, expectedDiskRevision: token))
        XCTAssertNotNil(store.loadError)
        try corrupt.write(to: store.fileURL)
        try store.recover(.demo, expectedDiskRevision: token)
        XCTAssertNil(store.loadError)
        XCTAssertEqual(ConfigurationStore(fileURL: store.fileURL).snapshot(), .demo)
        let backups = try FileManager.default.contentsOfDirectory(at: store.recoveryBackupDirectory, includingPropertiesForKeys: nil)
        XCTAssertEqual(backups.count, 2)
        let raw = try XCTUnwrap(backups.first { !$0.lastPathComponent.hasSuffix(".metadata.json") })
        let sidecar = try XCTUnwrap(backups.first { $0.lastPathComponent.hasSuffix(".metadata.json") })
        let metadataBytes = try Data(contentsOf: sidecar)
        let metadata = try JSONDecoder().decode(ConfigurationStore.RecoveryMetadata.self, from: metadataBytes)
        XCTAssertTrue(raw.lastPathComponent.hasPrefix("recovery-"))
        XCTAssertEqual(try Data(contentsOf: raw), corrupt)
        XCTAssertTrue(ConfigurationRecovery.isRawCandidate(raw))
        XCTAssertFalse(ConfigurationRecovery.isRawCandidate(sidecar))
        XCTAssertFalse(ConfigurationRecovery.isRawCandidate(URL(fileURLWithPath: "/tmp/RECOVERY.METADATA.JSON")))
        XCTAssertEqual(metadata.rawFileName, raw.lastPathComponent)
        XCTAssertEqual(metadata.byteCount, corrupt.count)
        XCTAssertEqual(metadata.sha256, ConfigurationSnapshot.revision(for: corrupt))
        XCTAssertEqual(metadata.observedSchemaVersion, "unknown")
        XCTAssertEqual(metadata.originalAppVersion, "unknown")
        XCTAssertEqual(metadata.originalAppVersionSource, "unknown")
        XCTAssertEqual(metadata.preservedBy.kind, "app")
        for file in [raw, sidecar] {
            let permissions = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber)
            XCTAssertEqual(permissions.intValue & 0o777, 0o600)
        }
        XCTAssertNotNil(ISO8601DateFormatter().date(from: metadata.preservedAt))
        for _ in 0..<7 {
            var next = store.snapshot(); next.profiles[0].isEnabled.toggle()
            try store.commit(next, previous: store.snapshot())
        }
        XCTAssertEqual(try Data(contentsOf: raw), corrupt)
        XCTAssertEqual(try Data(contentsOf: sidecar), metadataBytes)
    }

    func testRecoveryBackupFailureAndInvalidCandidatePreserveOriginal() throws {
        let (root, original) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let corrupt = Data("bad".utf8)
        try corrupt.write(to: original.fileURL)
        let store = ConfigurationStore(fileURL: original.fileURL)
        try Data().write(to: store.recoveryBackupDirectory)
        let token = try store.recoveryRevision()
        XCTAssertThrowsError(try store.recover(.demo, expectedDiskRevision: token))
        var invalid = store.snapshot(); invalid.schemaVersion = 999
        XCTAssertThrowsError(try store.recover(invalid, expectedDiskRevision: token))
        XCTAssertEqual(try Data(contentsOf: store.fileURL), corrupt)
        XCTAssertNotNil(store.loadError)
    }

    func testRecoveryReadbackFailureNeverPublishesAndLeavesPartialEvidence() throws {
        for fault in 0..<5 {
            let (root, original) = temporaryStore()
            defer { try? FileManager.default.removeItem(at: root) }
            let rawBytes = Data(#"{"schemaVersion":3,"untouched":"old raw bytes"}"#.utf8)
            try rawBytes.write(to: original.fileURL)
            let store = ConfigurationStore(fileURL: original.fileURL)
            let before = store.snapshot(), token = try store.recoveryRevision()
            if fault == 4 {
                store.recoveryRawWrittenHook = { _, metadata in
                    try FileManager.default.createDirectory(at: metadata, withIntermediateDirectories: false)
                }
            }
            store.recoveryVerificationHook = { raw, metadata in
                switch fault {
                case 0: try Data("altered".utf8).write(to: raw)
                case 1: try Data("{}".utf8).write(to: metadata)
                case 2: try FileManager.default.removeItem(at: metadata)
                default: try Data("new external bytes".utf8).write(to: store.fileURL)
                }
            }
            XCTAssertThrowsError(try store.recover(.demo, expectedDiskRevision: token))
            XCTAssertEqual(store.snapshot(), before)
            XCTAssertNotNil(store.loadError)
            XCTAssertEqual(try Data(contentsOf: store.fileURL), fault == 3 ? Data("new external bytes".utf8) : rawBytes)
            let copies = try FileManager.default.contentsOfDirectory(at: store.recoveryBackupDirectory, includingPropertiesForKeys: nil)
            XCTAssertFalse(copies.isEmpty)
            store.recoveryVerificationHook = nil
            store.recoveryRawWrittenHook = nil
            let nextToken = try store.recoveryRevision()
            try store.recover(.demo, expectedDiskRevision: nextToken)
            let after = try FileManager.default.contentsOfDirectory(at: store.recoveryBackupDirectory, includingPropertiesForKeys: nil)
            XCTAssertEqual(after.count, copies.count + 2)
            XCTAssertTrue(Set(copies).isSubset(of: Set(after)))
        }
    }

    func testManualVersionRollbackProcedureUsingOnlyIsolatedCopies() throws {
        // Rehearse the documented manual procedure, not an App restore feature.
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let old = try Data(contentsOf: repository.appendingPathComponent("SpiraTests/Fixtures/Configuration/schema-3-package-12-prepublic.json"))
        let (root, initial) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: root) }
        try old.write(to: initial.fileURL)
        let store = ConfigurationStore(fileURL: initial.fileURL)
        try store.recover(.demo, expectedDiskRevision: store.recoveryRevision())
        let oldRaw = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: store.recoveryBackupDirectory,
            includingPropertiesForKeys: nil).first { ConfigurationRecovery.isRawCandidate($0) })
        let oldMetadata = oldRaw.deletingPathExtension().appendingPathExtension("metadata.json")
        let latest = try Data(contentsOf: store.fileURL)
        let newRaw = store.recoveryBackupDirectory.appendingPathComponent("manual-latest.json")
        let newMetadata = newRaw.deletingPathExtension().appendingPathExtension("metadata.json")
        let metadata = ConfigurationStore.RecoveryMetadata(rawFileName: newRaw.lastPathComponent,
            byteCount: latest.count, sha256: ConfigurationSnapshot.revision(for: latest),
            preservedAt: ISO8601DateFormatter().string(from: Date()),
            preservedBy: .init(kind: "manual", bundleIdentifier: "unknown", version: "unknown", build: "unknown"),
            observedSchemaVersion: "4", formatInformationSource: "raw.schemaVersion",
            originalAppVersion: "unknown", originalAppVersionSource: "unknown")
        try latest.write(to: newRaw, options: .withoutOverwriting)
        try JSONEncoder().encode(metadata).write(to: newMetadata, options: .withoutOverwriting)
        func verified(_ raw: URL, _ metadata: URL) throws -> Data {
            let bytes = try Data(contentsOf: raw)
            let record = try JSONDecoder().decode(ConfigurationStore.RecoveryMetadata.self, from: Data(contentsOf: metadata))
            guard record.rawFileName == raw.lastPathComponent, record.byteCount == bytes.count,
                  record.sha256 == ConfigurationSnapshot.revision(for: bytes) else { throw CocoaError(.fileReadCorruptFile) }
            return bytes
        }
        XCTAssertEqual(try verified(newRaw, newMetadata), latest)
        XCTAssertEqual(try Data(contentsOf: store.fileURL), latest)
        // A changed old copy must fail the final recheck before active bytes are replaced.
        try Data("changed".utf8).write(to: oldRaw)
        XCTAssertThrowsError(try verified(oldRaw, oldMetadata))
        XCTAssertEqual(try Data(contentsOf: store.fileURL), latest)
        try old.write(to: oldRaw)
        let restored = try verified(oldRaw, oldMetadata)
        try restored.write(to: store.fileURL, options: .atomic)
        XCTAssertEqual(try Data(contentsOf: store.fileURL), old)
        XCTAssertEqual(try verified(newRaw, newMetadata), latest)
        XCTAssertEqual(try verified(oldRaw, oldMetadata), old)
        XCTAssertNotNil(ConfigurationStore(fileURL: store.fileURL).loadError)
    }

    func testRecoveryCannotTreatDisappearedRejectedSourceAsFirstCreation() throws {
        let (root, initial) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("{\"schemaVersion\":3}".utf8).write(to: initial.fileURL)
        let store = ConfigurationStore(fileURL: initial.fileURL)
        XCTAssertNotNil(store.loadError)
        try FileManager.default.removeItem(at: store.fileURL)
        let token = try store.recoveryRevision()
        XCTAssertEqual(token, "missing")
        XCTAssertThrowsError(try store.recover(.demo, expectedDiskRevision: token))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))
        XCTAssertNotNil(store.loadError)
    }

    func testRecoveryCannotReplaceADisappearedAcceptedSourceWithFallbackBytes() throws {
        let (root, store) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.removeItem(at: store.fileURL)
        XCTAssertThrowsError(try store.recover(.demo, expectedDiskRevision: "missing"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.recoveryBackupDirectory.path))
    }

    func testRetryAcceptsRepairedFileButDoesNotCreateMissingSource() throws {
        let (root, original) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let valid = try Data(contentsOf: original.fileURL)
        try Data("bad".utf8).write(to: original.fileURL)
        let store = ConfigurationStore(fileURL: original.fileURL)
        XCTAssertThrowsError(try store.reload())
        try FileManager.default.removeItem(at: store.fileURL)
        XCTAssertThrowsError(try store.reload())
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))
        try valid.write(to: store.fileURL)
        try store.reload()
        XCTAssertNil(store.loadError)
        var next = store.snapshot(); next.profiles[0].isEnabled.toggle()
        try store.commit(next, previous: store.snapshot())
    }

    func testPreviousNativeSchemaCapturesEffectiveSizesWithoutMaterializingInheritedEdges() throws {
        var original = SpiraConfiguration.withSampleAppDials
        let appID = original.profiles[1].id
        original = try GestureConfigurationCommand.enable(profileID: appID, edge: .top).applying(to: original)
        original = try GestureConfigurationCommand.disable(profileID: appID, edge: .bottom).applying(to: original)
        let defaultSize = EdgeTriggerSize(depth: 0.1, length: 0.35)
        let overrideSize = EdgeTriggerSize(depth: 0.05, length: 0.25)
        let encoder = JSONEncoder()
        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(original)) as? [String: Any])
        var profiles = try XCTUnwrap(root["profiles"] as? [[String: Any]])
        for index in profiles.indices {
            var edges = try XCTUnwrap(profiles[index]["edges"] as? [String: [String: Any]])
            for (key, var edge) in edges {
                guard var binding = edge["settings"] as? [String: Any] else { continue }
                let slot = try XCTUnwrap(GestureStartRegion(rawValue: key))
                binding["startRect"] = try JSONSerialization.jsonObject(with: encoder.encode(EdgeActivationRegion.standardRect(for: slot)))
                binding.removeValue(forKey: "triggerSize")
                if index == 1 && key == "bottom" {
                    binding["triggerSizeOverride"] = try JSONSerialization.jsonObject(with: encoder.encode(overrideSize))
                }
                edge["settings"] = binding
                edges[key] = edge
            }
            profiles[index]["edges"] = edges
        }
        root["schemaVersion"] = 9
        root["edgeTriggerSize"] = try JSONSerialization.jsonObject(with: encoder.encode(defaultSize))
        root["profiles"] = profiles
        let legacy = try JSONSerialization.data(withJSONObject: root)
        XCTAssertThrowsError(try JSONDecoder().decode(SpiraConfiguration.self, from: legacy))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("config.json")
        try legacy.write(to: url)
        let store = ConfigurationStore(fileURL: url)
        XCTAssertNil(store.loadError)
        let converted = store.snapshot()
        XCTAssertEqual(converted, try ConfigurationRecovery.candidate(legacy))
        XCTAssertEqual(converted.defaultProfile.edges[.top]?.settings?.triggerSize, defaultSize)
        XCTAssertEqual(converted.profiles[1].edges[.top]?.settings?.triggerSize, defaultSize)
        XCTAssertEqual(converted.profiles[1].edges[.bottom]?.settings?.triggerSize, overrideSize)
        XCTAssertTrue(converted.profiles[1].edges[.bottom]?.isDisabled == true)
        XCTAssertNil(converted.profiles[1].edges[.left])
        XCTAssertEqual(converted.sourceEntries, original.sourceEntries)
        XCTAssertEqual(try Data(contentsOf: url), legacy)
        let saved = try GestureConfigurationCommand.patch(profileID: AppProfile.defaultID, edge: .top,
            parameters: .init(values: [.regionSpan: .number(0.3)]), presentation: nil, valueMapping: nil).applying(to: converted)
        try store.commit(saved, previous: converted)
        XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: Data(contentsOf: url)), saved)
        let backups = try FileManager.default.contentsOfDirectory(at: store.recoveryBackupDirectory, includingPropertiesForKeys: nil)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(backups.first)), legacy)
    }

    func testRecoveryReadsNativeBackupsAndRejectsRetiredTransferFiles() throws {
        let configuration = SpiraConfiguration.demo
        let native = try JSONEncoder().encode(configuration)
        XCTAssertEqual(try ConfigurationStore.recoveryCandidate(native), configuration)
        var retired = try XCTUnwrap(JSONSerialization.jsonObject(with: native) as? [String: Any])
        retired.removeValue(forKey: "sourceEntries")
        for kind in ["configuration", "profile", "dial"] {
            retired["kind"] = kind
            XCTAssertThrowsError(try ConfigurationStore.recoveryCandidate(JSONSerialization.data(withJSONObject: retired)))
        }
        XCTAssertThrowsError(try ConfigurationStore.recoveryCandidate(Data("{\"schemaVersion\":999}".utf8)))
    }

    func testOversizedWriteCannotCreateAFileTheNextLaunchWouldReject() throws {
        let (root, store) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let previous = store.snapshot(), bytes = try Data(contentsOf: store.fileURL)
        var next = previous
        next.fixtureAction(0) { $0.name = String(repeating: "x", count: ConfigurationDocumentLimit.maximumBytes) }
        try ConfigurationValidator.validate(next)
        XCTAssertThrowsError(try store.commit(next, previous: previous))
        XCTAssertEqual(store.snapshot(), previous)
        XCTAssertEqual(try Data(contentsOf: store.fileURL), bytes)
        XCTAssertNil(ConfigurationStore(fileURL: store.fileURL).loadError)
    }

    private func temporaryStore() -> (URL, ConfigurationStore) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return (root, ConfigurationStore(fileURL: root.appendingPathComponent("config.json")))
    }
}
