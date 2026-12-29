import AppKit
import SpiraExtensionIO
import XCTest
import SpiraExtensionKit

@MainActor final class SharedActionContractTests: XCTestCase {
    func testApplicationDialMutationIsStrictIdentityOnlyData() throws {
        let value = DialConfigurationMutation.Application(name:"Finder",bundleIdentifier:"com.apple.finder")
        let bytes = try JSONEncoder().encode(value)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with:bytes) as? [String:Any])
        XCTAssertEqual(Set(object.keys),["name","bundleIdentifier"])
        var old = object; old["icon"] = "app"
        XCTAssertThrowsError(try JSONDecoder().decode(DialConfigurationMutation.Application.self,from:JSONSerialization.data(withJSONObject:old)))
    }
    private var checkout: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() }
    func testWindowPackageInstallApplySaveAndBackupRestore() async throws {
        let package = try ExtensionPackageLoader.load(from: checkout.appendingPathComponent("Packages/SpiraExtensionKit/Examples/WindowHalves"))
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let definitions = try GestureSourceAdapter.definitions(from: package, locale: "zh-Hant")
        let store = ConfigurationStore(fileURL: root.appendingPathComponent("config.json"))
        let previous = store.snapshot()
        var acquired = previous
        acquired.sourceEntries.append(.init(package: package, acquisition: .externalFile))
        try store.commit(acquired, previous: previous)
        let model = SettingsFeatureModel(dependencies: .init(load: store.snapshot, configurationAccess: .memory(load: store.snapshot, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous
                try store.commit(next, previous: previous)
            }),
            chooseApplication: { nil }, contentCatalog: { config, locale, _ in try .fixture(configuration: config, locale: locale, gestures: definitions) }))
        let binding = try XCTUnwrap(model.gestures.first { $0.id == "top" })
        XCTAssertTrueValue(await model.applyGesture(definitions[0].reference, to: binding, profileID: model.selectedProfileID))
        let applied = try XCTUnwrap(model.configuration.defaultProfile.gestureBindings.first { $0.id == "top" })
        XCTAssertEqual(model.configuration.action(try XCTUnwrap(applied.negativeActionIDs.first))?.configuration, .windowCommand(.leftHalf))
        XCTAssertTrueValue(definitions[0].actions.allSatisfy { $0.isConfigured && $0.capability == .oneShot })
        let expected = store.snapshot()
        XCTAssertEqual(ConfigurationStore(fileURL: store.fileURL).snapshot(), expected)
        let exported = try ConfigurationSnapshot.encodeForStorage(expected)
        let target = ConfigurationStore(fileURL: root.appendingPathComponent("target.json"))
        _ = try target.configurationEngine.perform([.replaceDocument(exported)], revision: target.read().revision)
        for action in definitions[0].actions {
            XCTAssertTrue(target.snapshot().actions.contains { $0.configuration == action.configuration })
            XCTAssertNil(target.snapshot().action(action.id))
        }
        XCTAssertEqual(store.snapshot(), expected)
    }
    func testAllPortableConfigurationsHaveExplicitNativeMappings() async throws {
        let sources: [ExtensionActionConfiguration] = [.volume, .brightness, .windowLayout(.init()), .windowCommand(.restore), .macOSShortcut(shortcutName: "Test"),
            .raycastCommand(deeplink: "raycast://extensions/example/tools/run"), .needsLocalSetup("raycastCommand"),
            .launchApplication(bundleIdentifier: "com.apple.finder"), .openURL("https://example.com"), .keyboardShortcut(.init(keyCode: 0, modifiers: [], display: "A"))]
        for source in sources { XCTAssertEqual(try GestureSourceAdapter.nativeConfiguration(source).portableDefinition, source) }
        XCTAssertThrowsError(try JSONDecoder().decode(ExtensionActionConfiguration.self, from: Data(#"{"type":"rectangleCommand","command":"unknown"}"#.utf8)))
        XCTAssertThrowsError(try GestureSourceAdapter.nativeConfiguration(.needsLocalSetup("shellCommand")))
        XCTAssertNil(ActionConfiguration.shellCommand(command: "test", workingDirectory: nil).portableDefinition)
    }
    @MainActor func testProcessExecutionReportsCompletionExitFailureAndLaunchFailure() async {
        let runner = CommandProcessRunner()
        let success = await ProcessActionExecutor.execute(runner, executable: "/usr/bin/true", arguments: [], timeout: 2)
        XCTAssertEqual(success, .success)
        let failed = await ProcessActionExecutor.execute(runner, executable: "/bin/sh", arguments: ["-c", "printf failure >&2; exit 7"], timeout: 2)
        XCTAssertEqual(failed.receipt.status, .failed)
        XCTAssertEqual(failed.receipt.diagnosticCode, "process.exit.7")
        XCTAssertTrue(failed.errorMessage?.contains("failure") == true)
        let missing = await ProcessActionExecutor.execute(runner, executable: "/missing", arguments: [], timeout: 2)
        XCTAssertEqual(missing.receipt.status, .failed)
    }

    func testShortcutAdapterPostsOnePairToCapturedPIDAndRejectsChangedTarget() async {
        let shortcut = ShortcutSpec(keyCode: 48, modifiers: [.control, .shift], display: "⌃⇧⇥")
        var delivered: [(CGEventType, pid_t, Int64, CGEventFlags)] = []
        let result = KeyboardShortcutExecutor.request(shortcut, targetPID: 123, foreground: { 123 }, permitted: { true },
            post: { delivered.append(($0.type, $1, $0.getIntegerValueField(.keyboardEventKeycode), $0.flags)) })
        XCTAssertEqual(result, .requested)
        XCTAssertEqual(delivered.map { $0.0 }, [.keyDown, .keyUp])
        XCTAssertEqual(delivered.map { $0.1 }, [123, 123])
        XCTAssertEqual(delivered.map { $0.2 }, [48, 48])
        XCTAssertTrueValue(delivered.allSatisfy { $0.3.contains([.maskControl, .maskShift]) })
        for (pid, front, permission) in [(123, 124, true), (123, 123, false), (0, 0, true)] {
            let rejected = KeyboardShortcutExecutor.request(shortcut, targetPID: pid_t(pid), foreground: { pid_t(front) }, permitted: { permission },
                post: { _, _ in XCTFail("Rejected shortcut must not post") })
            XCTAssertEqual(rejected.receipt.status, .unavailable)
        }
        var checks = 0
        let raced = KeyboardShortcutExecutor.request(shortcut, targetPID: 123, foreground: {
            checks += 1; return checks == 1 ? 123 : 124
        }, permitted: { true }, post: { _, _ in XCTFail("Target changed before delivery") })
        XCTAssertEqual(raced.receipt.status, .unavailable)
    }

    func testScreenshotShortcutsUseSystemStreamWithTheSameSafetyChecks() {
        for (key, modifiers): (UInt16, [ShortcutModifier]) in [
            (20, [.command, .shift]), (21, [.command, .shift]), (23, [.command, .shift]),
            (20, [.command, .shift, .control]), (21, [.command, .shift, .control])
        ] {
            let shortcut = ShortcutSpec(keyCode: key, modifiers: modifiers, display: "fixture")
            var events: [CGEvent] = []
            let result = KeyboardShortcutExecutor.request(shortcut, targetPID: 123,
                foreground: { 123 }, permitted: { true },
                post: { _, _ in XCTFail("Screenshot must reach the system hotkey handler") },
                postSystem: { events.append($0) })
            XCTAssertEqual(result, .requested)
            XCTAssertEqual(events.map(\.type), [.keyDown, .keyUp])
            XCTAssertEqual(events.map { $0.getIntegerValueField(.keyboardEventKeycode) }, [Int64(key), Int64(key)])
            XCTAssertTrue(events.allSatisfy { $0.flags.contains([.maskCommand, .maskShift]) })
            XCTAssertEqual(events.first?.flags.contains(.maskControl), modifiers.contains(.control))
            for (front, permission) in [(124, true), (123, false)] {
                let rejected = KeyboardShortcutExecutor.request(shortcut, targetPID: 123,
                    foreground: { pid_t(front) }, permitted: { permission },
                    post: { _, _ in XCTFail("Ineligible shortcut") },
                    postSystem: { _ in XCTFail("Ineligible system shortcut") })
                XCTAssertEqual(rejected.receipt.status, .unavailable)
            }
            var checks = 0
            let raced = KeyboardShortcutExecutor.request(shortcut, targetPID: 123,
                foreground: { checks += 1; return checks == 1 ? 123 : 124 }, permitted: { true },
                post: { _, _ in XCTFail("Foreground changed") },
                postSystem: { _ in XCTFail("Foreground changed") })
            XCTAssertEqual(raced.receipt.status, .unavailable)
        }
    }

    func testOtherShortcutsStayTargetedEvenWithScreenshotKeyCodes() {
        for (key, modifiers): (UInt16, [ShortcutModifier]) in [
            (23, [.command]), (20, [.command, .shift, .option]), (23, [.command, .shift, .control]),
            (0, [.command, .shift])
        ] {
            var posts = 0
            let result = KeyboardShortcutExecutor.request(.init(keyCode: key, modifiers: modifiers, display: "fixture"),
                targetPID: 123, foreground: { 123 }, permitted: { true },
                post: { _, pid in XCTAssertEqual(pid, 123); posts += 1 },
                postSystem: { _ in XCTFail("App shortcut must stay targeted") })
            XCTAssertEqual(result, .requested)
            XCTAssertEqual(posts, 2)
        }
    }

    func testMacOSShortcutSaveReopenAndBackupKeepTargetAndProfileScope() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConfigurationStore(fileURL: root.appendingPathComponent("config.json"))
        let model = SettingsFeatureModel(dependencies: .init(load: store.snapshot, configurationAccess: .memory(load: store.snapshot, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous
                try store.commit(next, previous: previous)
            }),
            chooseApplication: { nil }))
        let before = model.configuration
        var action = before.actions[0]; action.configuration = .macOSShortcut("Fixture Reading")
        XCTAssertTrueValue(await model.updateAction(action))
        let reopened = ConfigurationStore(fileURL: store.fileURL)
        XCTAssertNil(reopened.loadError)
        XCTAssertEqual(reopened.snapshot().action(action.id)?.configuration, action.configuration)
        var expected = before
        expected.profiles = before.profiles.map { $0.mappingOwnedActions { $0.id == action.id ? action : $0 } }
        XCTAssertEqual(reopened.snapshot().profiles, expected.profiles)
        let data = try ConfigurationSnapshot.encodeForStorage(reopened.snapshot())
        let exported = try ConfigurationRecovery.candidate(data)
        XCTAssertEqual(exported.actions.first { $0.id == action.id }?.configuration, .macOSShortcut("Fixture Reading"))
    }

    func testApplicationDialSaveReopenAndBackupPreserveUserSelectionOrder() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConfigurationStore(fileURL: root.appendingPathComponent("config.json"))
        let model = SettingsFeatureModel(dependencies: .init(load: store.snapshot, configurationAccess: .memory(load: store.snapshot, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous
                try store.commit(next, previous: previous)
            }),
            chooseApplication: { nil }))
        let apps = [SettingsApplication(name: "Second", bundleIdentifier: "fixture.second"), SettingsApplication(name: "First", bundleIdentifier: "fixture.first")]
        let setup = await model.requestDialSetup(.applications(apps.map {
            .init(name: $0.name, bundleIdentifier: $0.bundleIdentifier)
        }), profileID: AppProfile.defaultID, previous: model.configuration)
        guard case .saved? = setup else { return XCTFail("Expected the Global Dial to save directly") }
        let reopened = ConfigurationStore(fileURL: store.fileURL)
        XCTAssertNil(reopened.loadError)
        let snapshot = reopened.snapshot()
        let ids = try XCTUnwrap(snapshot.defaultProfile.dial?.actionIDs)
        XCTAssertEqual(ids.compactMap { snapshot.action($0)?.configuration }, apps.map { .launchApplication(bundleIdentifier: $0.bundleIdentifier) })
        let document = try ConfigurationRecovery.candidate(ConfigurationSnapshot.encodeForStorage(snapshot))
        XCTAssertEqual(document.profiles.first { $0.isDefault }?.dial?.actionIDs, ids)
    }

    func testApplicationTargetSaveReopenAndBackupPreserveProfileIdentity() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConfigurationStore(fileURL: root.appendingPathComponent("config.json"))
        let before = store.snapshot()
        let fixture = try ExtensionPackageLoader.load(from: checkout.appendingPathComponent("Packages/SpiraExtensionKit/Examples/CustomIcons"))
        let application = SettingsApplication(name: "Finder", bundleIdentifier: "com.apple.finder")
        let action = application.applying(to: .init(name: "My App", icon: "app", configuration: .launchApplication(bundleIdentifier: "")), replaceName: false)
        var next = before; next.fixtureAddDialAction(action)
        try store.commit(next, previous: before)
        let reopened = ConfigurationStore(fileURL: store.fileURL)
        XCTAssertNil(reopened.loadError)
        XCTAssertEqual(reopened.snapshot().action(action.id), action)
        XCTAssertEqual(reopened.snapshot().profiles[1...], before.profiles[1...])
        let exported = try ConfigurationSnapshot.encodeForStorage(reopened.snapshot())
        let document = try ConfigurationRecovery.candidate(exported)
        XCTAssertEqual(document.actions.first { $0.id == action.id }?.configuration, action.configuration)
        XCTAssertEqual(document.actions.first { $0.id == action.id }?.icon, action.icon)
    }

}
