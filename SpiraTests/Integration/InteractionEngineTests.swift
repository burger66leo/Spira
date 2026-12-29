import XCTest
import CoreGraphics
import SpiraExtensionKit

final class InteractionEngineTests: XCTestCase {
    func testAllCenteredWindowEdgesExecuteOnlyOnValidRelease() {
        let configuration = SpiraConfiguration.demo
        for edge in GestureStartRegion.edges {
            let engine = InteractionEngine()
            func sample(_ coordinate: Double, _ time: Double, lift: Bool = false) -> TouchFrame {
                let point: CGPoint
                switch edge {
                case .top: point = .init(x: coordinate, y: 0.99)
                case .bottom: point = .init(x: coordinate, y: 0.01)
                case .left: point = .init(x: 0.01, y: coordinate)
                case .right: point = .init(x: 0.99, y: coordinate)
                case .center: point = .zero
                }
                return .init(deviceID: 1, time: time, fingers: lift ? [] : [.init(id: 1, x: point.x, y: point.y)])
            }
            func feed(_ frame: TouchFrame) -> [InteractionEffect] {
                engine.process(frame, interceptionReady: true, profile: { configuration.resolvedProfile(for: nil) })
            }
            XCTAssertTrue(completions(feed(sample(0.5, 0))).isEmpty, "\(edge)")
            XCTAssertTrue(completions(feed(sample(0.75, 0.01))).isEmpty, "\(edge)")
            let finished = completions(feed(sample(0.75, 0.02, lift: true)))
            XCTAssertEqual(finished.count, 1, "\(edge)")
            XCTAssertNotNil(finished.first?.action, "\(edge)")
            XCTAssertTrue(completions(feed(sample(0.75, 0.03, lift: true))).isEmpty, "\(edge)")
            let neutralEngine = InteractionEngine()
            func neutralFeed(_ frame: TouchFrame, ready: Bool = true) -> [InteractionEffect] {
                neutralEngine.process(frame, interceptionReady: ready, profile: { configuration.resolvedProfile(for: nil) })
            }
            _ = neutralFeed(sample(0.5, 1))
            _ = neutralFeed(sample(0.75, 1.01))
            _ = neutralFeed(sample(0.5, 1.02))
            XCTAssertTrue(completions(neutralFeed(sample(0.5, 1.03, lift: true))).allSatisfy { $0.action == nil }, "\(edge) neutral")
            _ = neutralFeed(sample(0.5, 2))
            _ = neutralFeed(sample(0.75, 2.01))
            let revoked = neutralFeed(sample(0.75, 2.02), ready: false)
            let revokedLift = neutralFeed(sample(0.75, 2.03, lift: true), ready: false)
            XCTAssertTrue(completions(revoked + revokedLift).allSatisfy { $0.action == nil }, "\(edge) permission")
        }
    }
    func testOneShotStageActionsCommitOnlyOnValidRelease() throws {
        let kinds: [ActionConfiguration] = [
            .keyboardShortcut(.init(keyCode: 38, modifiers: [], display: "J")),
            .launchApplication(bundleIdentifier: "com.apple.finder"), .openURL("https://example.com"),
            .macOSShortcut("Example"), .raycastCommand("raycast://extensions/raycast/tools/search"),
            .localCommand(executable: "/usr/bin/printf", arguments: ["%s", "example"]),
            .shellCommand(command: "printf example", workingDirectory: nil), .appleScript("return 1")
        ]
        for kind in kinds {
            var configuration = SpiraConfiguration.demo
            let index = try XCTUnwrap(configuration.profiles[0].gestureBindings.firstIndex { $0.startRegion == .top })
            let actionIndex = try XCTUnwrap(configuration.actions.firstIndex { $0.id == "window.leftHalf" })
            configuration.fixtureAction(actionIndex) { $0.configuration = kind }
            configuration.profiles[0].fixtureGesture(index) { $0.interaction = .staged([.init(negativeActionID: "window.leftHalf", positiveActionID: "window.leftHalf")]); $0.editingPolicy = .unrestricted }
            configuration.fixtureConstructOwners()
            try ConfigurationValidator.validate(configuration)
            let engine = InteractionEngine()
            func feed(_ x: Double, _ time: Double, released: Bool = false) -> [InteractionEffect] {
                engine.process(edgeFrame(x, time, released: released), interceptionReady: true, profile: { configuration.resolvedProfile(for: nil) })
            }
            XCTAssertTrue(completions(feed(0.5, 0)).isEmpty, "\(kind)")
            XCTAssertTrue(completions(feed(0.75, 0.01)).isEmpty, "\(kind)")
            let result = completions(feed(0.75, 0.02, released: true))
            XCTAssertEqual(result.count, 1, "\(kind)")
            XCTAssertEqual(result.first?.action?.configuration, kind)
            XCTAssertTrue(completions(feed(0.75, 0.03, released: true)).isEmpty)
            let cancel = InteractionEngine()
            _ = cancel.process(edgeFrame(0.5, 1), interceptionReady: true, profile: { configuration.resolvedProfile(for: nil) })
            _ = cancel.process(edgeFrame(0.75, 1.01), interceptionReady: true, profile: { configuration.resolvedProfile(for: nil) })
            XCTAssertTrue(completions(cancel.cancel(.executionDisabled)).allSatisfy { $0.action == nil })
        }
    }
    func testCenteredResolveShuttleRequestsTiersAndNeutralBeforeRelease() throws {
        var original = SpiraConfiguration.demo
        original.profiles.append(.init(id: "resolve", bundleIdentifier: "com.blackmagic-design.DaVinciResolve", isEnabled: true))
        original.sourceEntries.append(.init(package: AppPackageResources.resolve, acquisition: .appResource))
        let definitions = AppPackageResources.initialGestures + (try! GestureSourceAdapter.definitions(from: AppPackageResources.resolve, locale: "en"))
        let definition = try XCTUnwrap(definitions.first { $0.reference.gestureID == "shuttle" })
        let binding = try XCTUnwrap(original.effectiveGestures(for: original.profiles.last!).first { $0.startRegion == .top })
        let edits = GestureSourceEdits(configuration: original, profileID: "resolve",
            gestures: original.effectiveGestures(for: original.profiles.last!), definitions: definitions)
        let configuration = try XCTUnwrap(edits.applyGesture(definition.reference, to: binding))
        try ConfigurationValidator.validate(configuration)
        let resolved = try XCTUnwrap(configuration.resolvedGestures(for: "com.blackmagic-design.DaVinciResolve").first { $0.binding.startRegion == .top })
        XCTAssertEqual(resolved.binding.triggerConfiguration, .init())
        XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: JSONEncoder().encode(configuration)), configuration)
        XCTAssertFalse(try XCTUnwrap(configuration.resolvedProfile(for: "com.apple.finder")).gestures.contains { $0.binding.origin?.packageID == "app.spira.resolve" })
        XCTAssertTrue(try XCTUnwrap(configuration.resolvedProfile(for: "com.blackmagic-design.DaVinciResolve")).gestures.contains { $0.binding.startRegion == .top })
        let engine = InteractionEngine()
        func feed(_ x: Double, _ time: Double, released: Bool = false) -> [InteractionEffect] {
            engine.process(edgeFrame(x, time, y: 0.99, released: released), interceptionReady: true,
                application: "com.blackmagic-design.DaVinciResolve", profile: { configuration.resolvedProfile(for: "com.blackmagic-design.DaVinciResolve") })
        }
        _ = feed(0.5, 0)
        XCTAssertTrue(feed(0.75, 0.01).contains { if case .shuttle(_, let tier) = $0 { return tier > 0 }; return false })
        XCTAssertTrue(feed(0.5, 0.02).contains { if case .shuttle(_, 0) = $0 { return true }; return false })
        XCTAssertTrue(feed(0.25, 0.03).contains { if case .shuttle(_, let tier) = $0 { return tier < 0 }; return false })
        XCTAssertEqual(completions(feed(0.25, 0.04, released: true)).count, 1)
        XCTAssertTrue(completions(feed(0.25, 0.05, released: true)).isEmpty)
    }
    func testCenteredVolumeUpdatesAndReleaseOrCancelRestores() throws {
        let original = SpiraConfiguration.demo
        let definition = try XCTUnwrap(AppPackageResources.initialGestures.first { $0.reference.gestureID == "volume" })
        let edits = GestureSourceEdits(configuration: original, profileID: AppProfile.defaultID,
            gestures: original.defaultProfile.gestureBindings, definitions: AppPackageResources.initialGestures)
        let binding = try XCTUnwrap(original.defaultProfile.gestureBindings.first { $0.startRegion == .bottom })
        let configuration = try XCTUnwrap(edits.applyGesture(definition.reference, to: binding))
        for outcome in ["retain", "neutral", "cancel"] {
            let engine = InteractionEngine()
            var value: Float = 0.5
            let provider = ContinuousActionSession.ValueProvider(read: { value }, write: { value = $0; return true })
            var session: ContinuousActionSession?
            func feed(_ frame: TouchFrame) -> [InteractionEffect] {
                let effects = engine.process(frame, interceptionReady: true, profile: { configuration.resolvedProfile(for: nil) })
                for effect in effects {
                    if case .continuous(let action, let delta, let mapping) = effect {
                        if session == nil { session = try? ContinuousActionSession.start(action: action, valueMapping: mapping, provider: provider).get() }
                        _ = session?.update(normalizedDelta: delta, valid: { true })
                    }
                }
                return effects
            }
            _ = feed(edgeFrame(0.5, 0, y: 0.01))
            _ = feed(edgeFrame(0.75, 0.01, y: 0.01))
            XCTAssertGreaterThan(value, 0.5, outcome)
            if outcome == "neutral" { _ = feed(edgeFrame(0.5, 0.02, y: 0.01)) }
            let effects = outcome == "cancel" ? engine.cancel(.executionDisabled) : feed(edgeFrame(0, 0.03, y: 0.01, released: true))
            let result = try XCTUnwrap(completions(effects).first)
            if result.commitContinuous && result.cancellationReason == nil { XCTAssertGreaterThan(value, 0.5) }
            else { _ = session?.cancel(); XCTAssertEqual(value, 0.5, accuracy: 0.0001) }
            XCTAssertEqual(result.commitContinuous && result.cancellationReason == nil, outcome == "retain")
        }
    }
    func testBlockedProfileDoesNotClaimInputAndCapturesProviderOnlyOnce() {
        let engine = InteractionEngine(); var reads = 0
        for sample in [edgeFrame(0.5, 0), edgeFrame(0.7, 0.01), edgeFrame(0, 0.02, released: true)] {
            XCTAssertTrue(engine.process(sample, interceptionReady: true, application: "org.example.blocked", profile: {
                reads += 1; return nil
            }).isEmpty)
        }
        XCTAssertEqual(reads, 1)
        XCTAssertNil(engine.profileContext)
    }
    func testProfileAppChangeCancelsStageAndContinuousUntilRelease() {
        for y in [0.995, 0.01] {
            let configuration = SpiraConfiguration.withSampleAppDials; let engine = InteractionEngine()
            func feed(_ sample: TouchFrame, _ app: String) -> [InteractionEffect] {
                engine.process(sample, interceptionReady: true, application: app, profile: { configuration.resolvedProfile(for: app) })
            }
            _ = feed(edgeFrame(0.5, 0, y: y), "com.apple.Safari")
            XCTAssertTrue(feed(edgeFrame(0.7, 0.01, y: y), "com.apple.Safari").contains { if case .begin = $0 { return true }; return false })
            let cancelled = feed(edgeFrame(0.72, 0.02, y: y), "com.apple.TextEdit")
            XCTAssertEqual(completions(cancelled).first?.cancellationReason, .applicationChanged)
            XCTAssertEqual(completions(cancelled).first?.profileContext?.profileID, "safari")
            XCTAssertFalse(completions(cancelled).first?.commitContinuous ?? true); assertReleased(cancelled)
            XCTAssertNil(completions(feed(edgeFrame(0.75, 0.03, y: y), "com.apple.Safari")).first?.action)
            _ = feed(edgeFrame(0, 0.04, released: true), "com.apple.TextEdit")
            XCTAssertNil(engine.profileContext)
            _ = feed(edgeFrame(0.5, 0.1, y: y), "com.apple.Safari")
            XCTAssertTrue(feed(edgeFrame(0.7, 0.11, y: y), "com.apple.Safari").contains { if case .begin = $0 { return true }; return false })
        }
    }
    func testDefaultContactCannotContinueInAppOwnedByCustomProfile() {
        let configuration = SpiraConfiguration.withSampleAppDials; let engine = InteractionEngine()
        _ = engine.process(edgeFrame(0.5, 0), interceptionReady: true, application: "org.example.other", profile: { configuration.resolvedProfile(for: "org.example.other") })
        _ = engine.process(edgeFrame(0.7, 0.01), interceptionReady: true, application: "org.example.other", profile: { configuration.resolvedProfile(for: "org.example.other") })
        let changed = engine.process(edgeFrame(0.72, 0.02), interceptionReady: true, application: "com.apple.Safari", profile: { configuration.resolvedProfile(for: "com.apple.Safari") })
        XCTAssertEqual(completions(changed).first?.cancellationReason, .applicationChanged)
        XCTAssertFalse(completions(changed).first?.profileContext?.matches("com.apple.Safari") ?? true)
    }
    func testForeignReleaseCannotResetFrozenProfile() {
        let configuration = SpiraConfiguration.withSampleAppDials; let engine = InteractionEngine()
        _ = engine.process(edgeFrame(0.5, 0), interceptionReady: true, application: "com.apple.Safari", profile: { configuration.resolvedProfile(for: "com.apple.Safari") })
        XCTAssertTrue(engine.process(edgeFrame(0, 0.01, device: 2, released: true), interceptionReady: true, application: "com.apple.TextEdit", profile: { nil }).isEmpty)
        XCTAssertEqual(engine.profileContext?.profileID, "safari")
        let release = engine.process(edgeFrame(0, 0.02, released: true), interceptionReady: true, application: "com.apple.TextEdit", profile: { nil })
        XCTAssertEqual(completions(release).first?.cancellationReason, .applicationChanged)
        XCTAssertNil(engine.profileContext)
    }
    func testExcludedWindowProfileCannotCapturePlatformContext() {
        let configuration = SpiraConfiguration.withSampleAppDials
        var profile = configuration.resolvedProfile(for: "com.apple.Safari")!
        profile = .init(context: profile.context, gestures: profile.gestures,
            dial: .init(configuration: .init(actionIDs: ["window.leftHalf"]), actions: [configuration.action("window.leftHalf")!]))
        let effects = InteractionEngine().process(frame(0, time: 0), interceptionReady: true, application: "com.apple.TextEdit", profile: { profile })
        XCTAssertTrue(effects.allSatisfy { if case .finish(let completion) = $0 { return completion.action == nil }; return false })
    }
    func testProfileSnapshotIsSharedAcrossTrackToDialHandoff() {
        let configuration = SpiraConfiguration.withSampleAppDials; let engine = InteractionEngine(); var reads = 0
        func provider() -> ResolvedInteractionProfile? { reads += 1; return configuration.resolvedProfile(for: "com.apple.Safari") }
        _ = engine.process(edgeFrame(0.5, 0), interceptionReady: true, application: "com.apple.Safari", profile: provider)
        for i in 0...25 { _ = engine.process(frame(Double(i), time: 0.01 + Double(i) * 0.01), interceptionReady: true, application: "com.apple.Safari", profile: provider) }
        let lift = engine.process(.init(deviceID: 1, time: 0.27, fingers: []), interceptionReady: true, application: "com.apple.Safari", profile: provider)
        XCTAssertEqual(reads, 1)
        XCTAssertEqual(completions(lift).last?.profileContext?.profileID, "safari")
        XCTAssertEqual(completions(lift).last?.action?.id, "safari.newTab")
    }
    private func frame(_ degrees: Double, time: Double) -> TouchFrame {
        let angle = -degrees * .pi / 180
        let x = 0.12 * cos(angle), y = 0.12 * sin(angle)
        return TouchFrame(deviceID: 1, time: time, fingers: [
            Finger(id: 1, x: 0.5 - x, y: 0.5 - y),
            Finger(id: 2, x: 0.5 + x, y: 0.5 + y)
        ])
    }

    private func feed(_ engine: InteractionEngine, _ frame: TouchFrame) -> [InteractionEffect] {
        engine.process(frame,
            interceptionReady: true,
            profile: { .init(context: .init(profileID: AppProfile.defaultID, bundleIdentifier: nil), gestures: [], dial: SpiraConfiguration.demo.resolvedDial(for: nil)) })
    }

    func testLiftExecutesSelectedRootAction() {
        let engine = InteractionEngine()
        for i in 0...25 { _ = feed(engine, frame(Double(i), time: Double(i) * 0.01)) }
        let lift = feed(engine, TouchFrame(deviceID: 1, time: 0.26, fingers: []))
        XCTAssertTrue(lift.contains { if case .finish(let completion) = $0 { return completion.action?.id == "default.finder" }; return false })
    }

    func testRotationRecoversAfterRejectedScrollLifts() {
        let engine = InteractionEngine()
        _ = feed(engine, frame(0, time: 0))
        let scroll = TouchFrame(deviceID: 1, time: 0.01, fingers: [
            Finger(id: 1, x: 0.38, y: 0.65),
            Finger(id: 2, x: 0.62, y: 0.65)
        ])
        _ = feed(engine, scroll)
        _ = feed(engine, TouchFrame(deviceID: 1, time: 0.02, fingers: []))

        var showedRing = false
        for i in 0...25 {
            let effects = feed(engine, frame(Double(i), time: 0.30 + Double(i) * 0.01))
            showedRing = showedRing || effects.contains { if case .show = $0 { return true }; return false }
        }
        XCTAssertTrue(showedRing)
    }

    func testRotationRecoversAfterRejectedClickLifts() {
        let engine = InteractionEngine()
        _ = feed(engine, frame(0, time: 0))
        _ = engine.rejectCandidateClick()
        _ = feed(engine, TouchFrame(deviceID: 1, time: 0.01, fingers: []))

        var showedRing = false
        for i in 0...25 {
            let effects = feed(engine, frame(Double(i), time: 0.30 + Double(i) * 0.01))
            showedRing = showedRing || effects.contains { if case .show = $0 { return true }; return false }
        }
        XCTAssertTrue(showedRing)
    }

    func testCandidateLiftReleasesPointerAndStartsFreshContact() {
        let engine = InteractionEngine()
        _ = feed(engine, frame(0, time: 0))
        _ = feed(engine, frame(1, time: 0.01))
        XCTAssertTrue(feed(engine, frame(2, time: 0.02)).contains {
            if case .inputPolicy(let policy) = $0 { return policy.pointerFrozen }; return false
        })
        XCTAssertTrue(feed(engine, TouchFrame(deviceID: 1, time: 0.03, fingers: [])).contains {
            if case .inputPolicy(let policy) = $0 { return !policy.pointerFrozen }; return false
        })
        XCTAssertTrue(feed(engine, frame(0, time: 0.04)).isEmpty)
    }

    func testPinchCancelsActiveRingWithoutExecutingSelection() {
        let engine = InteractionEngine()
        for i in 0...25 { _ = feed(engine, frame(Double(i), time: Double(i) * 0.01)) }
        var effects: [InteractionEffect] = []
        let angle = -25.0 * .pi / 180
        for i in 1...5 {
            let radius = 0.12 + Double(i) * 0.01
            let x = radius * cos(angle), y = radius * sin(angle)
            effects += feed(engine, TouchFrame(deviceID: 1, time: 0.25 + Double(i) * 0.01, fingers: [
                Finger(id: 1, x: 0.5 - x, y: 0.5 - y),
                Finger(id: 2, x: 0.5 + x, y: 0.5 + y)
            ]))
        }
        effects += feed(engine, TouchFrame(deviceID: 1, time: 0.31, fingers: []))
        XCTAssertTrue(effects.contains { if case .inputPolicy(let policy) = $0 { return !policy.suppress && !policy.pointerFrozen }; return false })
        XCTAssertTrue(effects.contains { if case .finish(let completion) = $0 { return completion.action == nil }; return false })
        XCTAssertFalse(effects.contains { if case .finish(let completion) = $0 { return completion.action != nil }; return false })
    }

    func testReturningToCenterCancels() {
        let engine = InteractionEngine()
        for i in 0...30 { _ = feed(engine, frame(Double(i), time: Double(i) * 0.01)) }
        for i in (0...30).reversed() {
            _ = feed(engine, frame(Double(i), time: 0.31 + Double(30 - i) * 0.01))
        }
        let lift = feed(engine, TouchFrame(deviceID: 1, time: 0.63, fingers: []))
        XCTAssertTrue(lift.contains { if case .finish(let completion) = $0 { return completion.action == nil }; return false })
    }

    func testHandConfigurationStaysCapturedUntilNextContact() {
        var hand = DialHandedness.right
        let engine = InteractionEngine(configuration: { .init(rotationSensitivity: 1, dialHandedness: hand) })
        _ = feed(engine, frame(0, time: 0))
        hand = .left
        for i in 1...45 { _ = feed(engine, frame(Double(i), time: Double(i) * 0.01)) }
        let rightLift = feed(engine, TouchFrame(deviceID: 1, time: 0.46, fingers: []))
        XCTAssertEqual(completions(rightLift).first?.action?.id, "default.terminal")
        for i in 0...45 { _ = feed(engine, frame(-Double(i), time: 0.50 + Double(i) * 0.01)) }
        let leftLift = feed(engine, TouchFrame(deviceID: 1, time: 0.96, fingers: []))
        XCTAssertEqual(completions(leftLift).first?.action?.id, "default.terminal")
    }

    func testSettingsSnapshotStaysStableUntilNextContact() {
        var sensitivity = 1.0
        let engine = InteractionEngine(configuration: {
            GestureConfiguration(rotationSensitivity: sensitivity)
        })
        _ = feed(engine, frame(0, time: 0))
        sensitivity = 56.0 / 116.0
        for i in 1...45 { _ = feed(engine, frame(Double(i), time: Double(i) * 0.01)) }
        let firstLift = feed(engine, TouchFrame(deviceID: 1, time: 0.46, fingers: []))
        XCTAssertTrue(firstLift.contains { if case .finish(let completion) = $0 { return completion.action?.id == "default.terminal" }; return false })

        for i in 0...45 {
            _ = feed(engine, frame(Double(i), time: 0.50 + Double(i) * 0.01))
        }
        let secondLift = feed(engine, TouchFrame(deviceID: 1, time: 0.96, fingers: []))
        XCTAssertTrue(secondLift.contains { if case .finish(let completion) = $0 { return completion.action?.id == "default.finder" }; return false })
    }
    func testDialHapticsCanBeDisabledWithoutChangingExecution() {
        var config = SpiraConfiguration.demo
        config.profiles[0].fixtureDial { $0.hapticEnabled = false }
        let engine = InteractionEngine()
        var effects: [InteractionEffect] = []
        for i in 0...25 {
            effects += engine.process(frame(Double(i), time: Double(i) * 0.01),
            interceptionReady: true,
            profile: { .init(context: .init(profileID: AppProfile.defaultID, bundleIdentifier: nil), gestures: [], dial: config.resolvedDial(for: nil)) })
        }
        effects += engine.process(TouchFrame(deviceID: 1, time: 0.26, fingers: []),
            interceptionReady: true,
            profile: { .init(context: .init(profileID: AppProfile.defaultID, bundleIdentifier: nil), gestures: [], dial: config.resolvedDial(for: nil)) })
        XCTAssertFalse(effects.contains { if case .tick = $0 { return true }; return false })
        XCTAssertTrue(effects.contains { if case .finish(let completion) = $0 { return completion.action?.id == "default.finder" }; return false })
    }

    private func edgeFrame(_ x: Double, _ time: Double, y: Double = 0.995, device: UInt = 1,
                           extraFinger: Bool = false, released: Bool = false, timeout: Bool = false) -> TouchFrame {
        var fingers = released ? [] : [Finger(id: 1, x: x, y: y)]
        if extraFinger { fingers.append(Finger(id: 2, x: 0.7, y: y)) }
        return .init(deviceID: device, time: time, fingers: fingers, isTimeout: timeout)
    }
    private func coordinated(_ engine: InteractionEngine, _ sample: TouchFrame, ready: Bool = true) -> [InteractionEffect] {
        engine.process(sample,
            interceptionReady: ready,
            profile: { .init(context: .init(profileID: AppProfile.defaultID, bundleIdentifier: nil), gestures: SpiraConfiguration.demo.resolvedGestures(for: nil), dial: SpiraConfiguration.demo.resolvedDial(for: nil)) })
    }
    private func completions(_ effects: [InteractionEffect]) -> [InteractionCompletion] {
        effects.compactMap { if case .finish(let value) = $0 { return value }; return nil }
    }
    private func assertReleased(_ effects: [InteractionEffect], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(effects.contains {
            if case .inputPolicy(let policy) = $0 { return !policy.suppress && !policy.pointerFrozen }
            return false
        }, file: file, line: line)
    }

    func testCustomWindowLayoutCapturesAtRecognitionAndCommitsCapturedAction() throws {
        var configuration = SpiraConfiguration.demo
        let index = try XCTUnwrap(configuration.defaultProfile.gestureBindings.firstIndex { $0.id == "top" })
        var binding = configuration.defaultProfile.gestureBindings[index]
        var action = try XCTUnwrap(configuration.action(binding.positiveActionIDs[0]))
        action.id = "custom.layout"; action.configuration = .windowLayout(.init())
        binding.localActions = [action]
        binding.interaction = .staged([.init(negativeActionID: action.id, positiveActionID: action.id)]); binding.editingPolicy = .unrestricted
        try InteractionOwnership.independentPositions(&binding)
        configuration.profiles[0].fixtureGesture(index) { $0 = binding }
        let engine = InteractionEngine()
        func feed(_ sample: TouchFrame) -> [InteractionEffect] {
            engine.process(sample,
            interceptionReady: true,
            profile: { .init(context: .init(profileID: AppProfile.defaultID, bundleIdentifier: nil), gestures: configuration.resolvedGestures(for: nil), dial: configuration.resolvedDial(for: nil)) })
        }
        let recognized = feed(edgeFrame(0.5, 0))
        XCTAssertTrue(recognized.contains { if case .captureNativeWindowContext = $0 { return true }; return false })
        let moving = feed(edgeFrame(0.7, 0.01))
        XCTAssertTrue(moving.contains { if case .begin(.track, captureNativeWindow: true) = $0 { return true }; return false })
        XCTAssertEqual(completions(feed(edgeFrame(0, 0.02, released: true))).first?.action?.configuration, action.configuration)
    }

    func testEdgeSelectionBeginsOnceAndCommitsOnceOnRealLift() {
        let engine = InteractionEngine()
        _ = coordinated(engine, edgeFrame(0.5, 0))
        var effects = coordinated(engine, edgeFrame(0.65, 0.01))
        effects += coordinated(engine, edgeFrame(0.8, 0.02))
        let starts = effects.filter { if case .begin(.track, _) = $0 { return true }; return false }
        XCTAssertEqual(starts.count, 1)
        XCTAssertTrue(starts.contains { if case .begin(.track, true) = $0 { return true }; return false })
        let lift = coordinated(engine, edgeFrame(0, 0.03, released: true))
        XCTAssertEqual(completions(lift).count, 1)
        XCTAssertEqual(completions(lift).first?.action?.id, "window.rightHalf")
        XCTAssertNil(completions(lift).first?.cancellationReason)
        assertReleased(lift)
        XCTAssertTrue(coordinated(engine, edgeFrame(0, 0.04, released: true)).isEmpty)
    }

    func testTimeoutCancelsBothGestureFamiliesWithoutCommitAndAllowsFreshContact() {
        for dial in [false, true] {
            let engine = InteractionEngine()
            if dial {
                for i in 0...25 { _ = coordinated(engine, frame(Double(i), time: Double(i) * 0.01)) }
            } else {
                _ = coordinated(engine, edgeFrame(0.5, 0))
                _ = coordinated(engine, edgeFrame(0.65, 0.01))
            }
            let effects = coordinated(engine, edgeFrame(0, 0.6, released: true, timeout: true))
            XCTAssertEqual(completions(effects).count, 1)
            XCTAssertEqual(completions(effects).first?.cancellationReason, .timeout)
            XCTAssertNil(completions(effects).first?.action)
            XCTAssertFalse(completions(effects).first!.commitContinuous)
            assertReleased(effects)
            _ = coordinated(engine, edgeFrame(0.5, 0.7))
            XCTAssertTrue(coordinated(engine, edgeFrame(0.65, 0.71)).contains { if case .trackPresentation = $0 { return true }; return false })
        }
    }

    func testExtraFingerCancelsActiveTrackAndDoesNotTransferToDial() {
        let engine = InteractionEngine()
        _ = coordinated(engine, edgeFrame(0.5, 0))
        _ = coordinated(engine, edgeFrame(0.65, 0.01))
        let extra = coordinated(engine, edgeFrame(0.65, 0.02, extraFinger: true))
        XCTAssertEqual(completions(extra).first?.cancellationReason, .extraFinger)
        assertReleased(extra)
        for i in 0...25 {
            let effects = coordinated(engine, frame(Double(i), time: 0.03 + Double(i) * 0.01))
            XCTAssertTrue(effects.isEmpty)
        }
        _ = coordinated(engine, edgeFrame(0, 0.3, released: true))
        _ = coordinated(engine, edgeFrame(0.5, 0.31))
        XCTAssertTrue(coordinated(engine, edgeFrame(0.65, 0.32)).contains { if case .begin(.track, _) = $0 { return true }; return false })
    }

    func testCandidateTrackTransfersToDialAndReleasesItsFreeze() {
        let engine = InteractionEngine()
        _ = coordinated(engine, edgeFrame(0.5, 0))
        _ = coordinated(engine, edgeFrame(0.53, 0.01))
        let handoff = coordinated(engine, frame(0, time: 0.02))
        XCTAssertEqual(completions(handoff).first?.cancellationReason, .handoff)
        assertReleased(handoff)
        var effects: [InteractionEffect] = []
        for i in 1...25 { effects += coordinated(engine, frame(Double(i), time: 0.02 + Double(i) * 0.01)) }
        XCTAssertTrue(effects.contains { if case .show = $0 { return true }; return false })
        XCTAssertFalse(effects.contains { if case .trackPresentation = $0 { return true }; return false })
    }

    func testPartialDialLiftFinishesOnceAndCannotRearmUntilFullRelease() {
        let engine = InteractionEngine()
        for i in 0...25 { _ = coordinated(engine, frame(Double(i), time: Double(i) * 0.01)) }
        let partial = coordinated(engine, edgeFrame(0.5, 0.26, y: 0.5))
        XCTAssertEqual(completions(partial).count, 1)
        XCTAssertNotNil(completions(partial).first?.action)
        assertReleased(partial)
        for i in 0...25 { XCTAssertTrue(coordinated(engine, frame(Double(i), time: 0.27 + Double(i) * 0.01)).isEmpty) }
        _ = coordinated(engine, edgeFrame(0, 0.53, released: true))
        var showed = false
        for i in 0...25 {
            showed = coordinated(engine, frame(Double(i), time: 0.54 + Double(i) * 0.01)).contains { if case .show = $0 { return true }; return false } || showed
        }
        XCTAssertTrue(showed)
    }

    func testInterceptionLossCancelsCandidatesAndActiveSessionsAndWaitsForRelease() {
        for dial in [false, true] {
            for activated in [false, true] {
                let engine = InteractionEngine()
                if dial {
                    for i in 0...(activated ? 25 : 2) { _ = coordinated(engine, frame(Double(i), time: Double(i) * 0.01)) }
                } else {
                    _ = coordinated(engine, edgeFrame(0.5, 0))
                    _ = coordinated(engine, edgeFrame(activated ? 0.65 : 0.53, 0.01))
                }
                let sample = dial ? frame(26, time: 0.26) : edgeFrame(0.65, 0.26)
                let loss = coordinated(engine, sample, ready: false)
                XCTAssertEqual(completions(loss).first?.cancellationReason, .interceptionUnavailable)
                assertReleased(loss)
                XCTAssertTrue(coordinated(engine, sample).isEmpty)
                _ = coordinated(engine, edgeFrame(0, 0.3, released: true))
                _ = coordinated(engine, edgeFrame(0.5, 0.31))
                XCTAssertTrue(coordinated(engine, edgeFrame(0.65, 0.32)).contains { if case .begin(.track, _) = $0 { return true }; return false })
            }
        }
    }

    func testUnavailableInterceptionAtContactStartCannotActivateWhenItRecoversMidContact() {
        let engine = InteractionEngine()
        _ = coordinated(engine, frame(0, time: 0), ready: false)
        for i in 1...25 { XCTAssertTrue(coordinated(engine, frame(Double(i), time: Double(i) * 0.01)).isEmpty) }
    }

    func testWindowStageCancelAndReleaseUseSameCompletionBoundary() {
        for cancel in [false, true] {
            let engine = InteractionEngine()
            _ = coordinated(engine, edgeFrame(0.5, 0, y: 0.01))
            let movement = coordinated(engine, edgeFrame(0.65, 0.01, y: 0.01))
            XCTAssertFalse(movement.contains { if case .continuous = $0 { return true }; return false })
            let finish = cancel ? engine.cancel(.executionDisabled) : coordinated(engine, edgeFrame(0, 0.02, released: true))
            XCTAssertEqual(completions(finish).first?.commitContinuous, false)
            XCTAssertEqual(completions(finish).first?.cancellationReason, cancel ? .executionDisabled : nil)
            if cancel { XCTAssertNil(completions(finish).first?.action) }
            else { XCTAssertNotNil(completions(finish).first?.action) }
            assertReleased(finish)
            if cancel {
                XCTAssertEqual(engine.observationSnapshot.phase, .cancelled)
                XCTAssertEqual(engine.observationSnapshot.cancellationReason, .executionDisabled)
            }
        }
    }

    func testOtherDeviceCannotEndAnActiveSession() {
        let engine = InteractionEngine()
        _ = coordinated(engine, edgeFrame(0.5, 0))
        _ = coordinated(engine, edgeFrame(0.65, 0.01))
        XCTAssertTrue(coordinated(engine, edgeFrame(0, 0.02, device: 2, released: true)).isEmpty)
        let lift = coordinated(engine, edgeFrame(0, 0.03, released: true))
        XCTAssertNotNil(completions(lift).first?.action)
        assertReleased(lift)
    }

    func testCandidateClickCancelsOnceAndCannotAcquireAgainWithinContact() {
        let engine = InteractionEngine()
        _ = coordinated(engine, edgeFrame(0.5, 0))
        _ = coordinated(engine, edgeFrame(0.53, 0.01))
        let cancel = engine.rejectCandidateClick()
        XCTAssertEqual(completions(cancel).first?.cancellationReason, .click)
        assertReleased(cancel)
        XCTAssertTrue(engine.rejectCandidateClick().isEmpty)
        XCTAssertTrue(coordinated(engine, edgeFrame(0.65, 0.02)).isEmpty)
    }

    func testFrameGapAndContactReplacementNeverCommitDialSelection() {
        for reason in [GestureCancellationReason.frameGap, .contactChanged] {
            let engine = InteractionEngine()
            for i in 0...25 { _ = coordinated(engine, frame(Double(i), time: Double(i) * 0.01)) }
            var changed = frame(26, time: reason == .frameGap ? 0.6 : 0.26)
            if reason == .contactChanged { changed = .init(deviceID: 1, time: 0.26, fingers: changed.fingers.map { Finger(id: $0.id + 10, x: $0.x, y: $0.y) }) }
            let effects = coordinated(engine, changed)
            XCTAssertEqual(completions(effects).first?.cancellationReason, reason)
            XCTAssertNil(completions(effects).first?.action)
            assertReleased(effects)
        }
    }

    func testUnexpectedlyDelayedLiftCancelsBothFamiliesInsteadOfCommittingStaleSelection() {
        for dial in [false, true] {
            let engine = InteractionEngine()
            if dial {
                for i in 0...25 { _ = coordinated(engine, frame(Double(i), time: Double(i) * 0.01)) }
            } else {
                _ = coordinated(engine, edgeFrame(0.5, 0))
                _ = coordinated(engine, edgeFrame(0.65, 0.01))
            }
            let effects = coordinated(engine, edgeFrame(0, 0.6, released: true))
            XCTAssertEqual(completions(effects).first?.cancellationReason, .frameGap)
            XCTAssertNil(completions(effects).first?.action)
            assertReleased(effects)
        }
    }

    func testUnifiedEffectsReleaseActualPointerAndScrollInterceptionOnCancellation() throws {
        for dial in [false, true] {
            let engine = InteractionEngine()
            let anchor = CGPoint(x: -300, y: 150)
            let suppressor = ScrollSuppressor(freezePreference: { true }, cursorPosition: { anchor }, moveCursor: { _ in })
            func apply(_ effects: [InteractionEffect]) {
                for effect in effects { if case .inputPolicy(let policy) = effect { suppressor.setPolicy(policy) } }
            }
            if dial {
                for i in 0...25 { apply(coordinated(engine, frame(Double(i), time: Double(i) * 0.01))) }
            } else {
                apply(coordinated(engine, edgeFrame(0.5, 0)))
                apply(coordinated(engine, edgeFrame(0.65, 0.01)))
            }
            let event = try XCTUnwrap(CGEvent(source: nil))
            XCTAssertTrue(suppressor.swallow(.mouseMoved, event))
            XCTAssertEqual(event.location, anchor)
            XCTAssertTrue(suppressor.swallow(.scrollWheel, event))
            apply(engine.cancel(.inputSessionReset))
            XCTAssertFalse(suppressor.swallow(.mouseMoved, event))
            XCTAssertFalse(suppressor.swallow(.scrollWheel, event))
        }
    }

    func testThirdFingerCancelsDialAndDoesNotRearmWithinContact() {
        let engine = InteractionEngine()
        for i in 0...25 { _ = coordinated(engine, frame(Double(i), time: Double(i) * 0.01)) }
        var extra = frame(26, time: 0.26)
        extra = .init(deviceID: 1, time: 0.26, fingers: extra.fingers + [Finger(id: 3, x: 0.8, y: 0.8)])
        let effects = coordinated(engine, extra)
        XCTAssertEqual(completions(effects).first?.cancellationReason, .extraFinger)
        XCTAssertNil(completions(effects).first?.action)
        assertReleased(effects)
        for i in 0...25 { XCTAssertTrue(coordinated(engine, frame(Double(i), time: 0.27 + Double(i) * 0.01)).isEmpty) }
    }

    func testLifecycleCancellationClearsBothFamiliesOnceWithoutCommitting() {
        for dial in [false, true] {
            for reason in [GestureCancellationReason.executionDisabled, .inputSessionReset, .shutdown] {
                let engine = InteractionEngine()
                if dial {
                    for i in 0...25 { _ = coordinated(engine, frame(Double(i), time: Double(i) * 0.01)) }
                } else {
                    _ = coordinated(engine, edgeFrame(0.5, 0))
                    _ = coordinated(engine, edgeFrame(0.65, 0.01))
                }
                let effects = engine.cancel(reason)
                XCTAssertEqual(completions(effects).count, 1)
                XCTAssertEqual(completions(effects).first?.cancellationReason, reason)
                XCTAssertNil(completions(effects).first?.action)
                assertReleased(effects)
                XCTAssertEqual(engine.observationSnapshot.cancellationReason, reason)
                XCTAssertTrue(engine.cancel(reason).isEmpty)
                _ = coordinated(engine, edgeFrame(0.5, 0.4))
                XCTAssertTrue(coordinated(engine, edgeFrame(0.65, 0.41)).contains { if case .begin(.track, _) = $0 { return true }; return false })
            }
        }
    }

}
