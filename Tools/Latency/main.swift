import AppKit
import SpiraExtensionKit

// This driver uses production Engine, ActionExecutor, completion ordering and scalar driver.
// Authored frames bypass hardware and InteractionController: never label these physical latency.
let arguments = CommandLine.arguments
func argument(_ name: String) -> String? { arguments.firstIndex(of: name).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } }
let output = URL(fileURLWithPath: argument("--output")!)
let count = Int(argument("--count") ?? "200")!
let recorder = TriggerLatency.shared
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

final class ReceiverView: NSView {
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) {
        let id = UInt64(bitPattern: event.cgEvent?.getIntegerValueField(.eventSourceUserData) ?? 0)
        guard id > 0 else { return }
        let trace = InputTrace(id: id, start: ProcessInfo.processInfo.systemUptime)
        recorder.mark(trace, .targetReceived)
        layer?.backgroundColor = (id % 2 == 0 ? NSColor.systemBlue : NSColor.systemOrange).cgColor
        recorder.mark(trace, .stateObserved)
        // This confirms the view model/layer mutation, not visible display presentation.
        try? recorder.export(to: output)
    }
}
let receiver = argument("--receiver") != nil
var window: NSWindow?
if receiver {
    window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 300, height: 160), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    window!.title = "Spira latency fixture"
    let view = ReceiverView(); view.wantsLayer = true
    window!.contentView = view; window!.makeKeyAndOrderFront(nil); window!.makeFirstResponder(view)
    app.activate(ignoringOtherApps: true)
    try recorder.export(to: output)
    FileManager.default.createFile(atPath: output.path + ".ready", contents: Data())
    app.run()
    exit(0)
}

let targetPID = argument("--target-pid").flatMap(Int32.init)
if targetPID != nil && !AXIsProcessTrusted() {
    print("Desktop probe unavailable: existing Accessibility access is required; no permissions were changed.")
    exit(2)
}
let fixtureResult = argument("--receiver-trace").map { URL(fileURLWithPath: $0) }
let keyAction = SpiraAction(id: "probe.key", name: "Probe", icon: "keyboard", configuration: .keyboardShortcut(.init(keyCode: 0, modifiers: [], display: "A")))
func profile(tap: Bool) -> ResolvedInteractionProfile {
    var binding = GestureBinding(id: "probe.edge", startRegion: .top, fingerCount: 1,
        triggerSize: .init(depth: 0.08, length: 0.8), axis: .horizontal,
        interaction: .staged([.init(negativeActionID: keyAction.id, positiveActionID: keyAction.id)]),
        armingSeconds: 0, isEnabled: true, hapticEnabled: false, freezePointer: false)
    if tap { binding.triggerConfiguration = .init(coverage: .wholeEdge, activation: .tap, tapActionID: keyAction.id) }
    let resolved = ResolvedGesture(binding: binding, actions: [keyAction])!
    return .init(context: .init(profileID: "probe", bundleIdentifier: nil), gestures: [resolved],
        dial: .init(configuration: .init(actionIDs: [keyAction.id]), actions: [keyAction]))
}
func frames(_ route: String) -> [TouchFrame] {
    if route == "dial" {
        return (0...65).map { degree in
            let a = -Double(degree) * .pi / 180, x = 0.12 * cos(a), y = 0.12 * sin(a)
            return TouchFrame(deviceID: 1, time: Double(degree) * 0.01, fingers: [
                Finger(id: 1, x: 0.5 - x, y: 0.5 - y), Finger(id: 2, x: 0.5 + x, y: 0.5 + y)])
        } + [TouchFrame(deviceID: 1, time: 0.66, fingers: [])]
    }
    return [TouchFrame(deviceID: 1, time: 0, fingers: [Finger(id: 1, x: 0.5, y: 0.97)]),
        TouchFrame(deviceID: 1, time: 0.01, fingers: [Finger(id: 1, x: route == "edge.tap" ? 0.5 : 0.8, y: 0.97)]),
        TouchFrame(deviceID: 1, time: 0.02, fingers: [])]
}
let executor = ActionExecutor(dependencies: .init(policy: { .run }, request: { _, context, valid, done in
    guard valid() else { done(.suppressed); return }
    if let pid = targetPID {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid, AXIsProcessTrusted(),
              let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) else { done(.suppressed); return }
        if let trace = context.latency {
            down.setIntegerValueField(.eventSourceUserData, value: Int64(bitPattern: trace.id))
            up.setIntegerValueField(.eventSourceUserData, value: Int64(bitPattern: trace.id))
        }
        down.postToPid(pid); up.postToPid(pid)
    }
    recorder.mark(context.latency, .submitted)
    done(.requested)
}, executeWindow: { _, _, _, done in done(.suppressed) }, captureControl: { _ in .failure(.unsupportedAction) }))

func awaitEffect(_ trace: InputTrace) async -> Bool {
    guard let fixtureResult else { return true }
    let deadline = ProcessInfo.processInfo.systemUptime + 1
    while ProcessInfo.processInfo.systemUptime < deadline {
        if let data = try? Data(contentsOf: fixtureResult), let snapshot = try? JSONDecoder().decode(TriggerLatency.Snapshot.self, from: data),
           snapshot.events.contains(where: { $0.trace.id == trace.id && $0.phase == .stateObserved }) { return true }
        try? await Task.sleep(nanoseconds: 2_000_000)
    }
    return false
}
Task { @MainActor in
    var failures = 0
    var targetLost = false
    for route in ["edge.tap", "edge.stage", "dial"] {
        let resolved = profile(tap: route == "edge.tap")
        // Warm-up is explicit in event metadata and excluded by report.
        for index in -20..<count {
            if targetLost { break }
            let engine = InteractionEngine()
            var terminal: InputTrace?
            var finish: InteractionCompletion?
            for var frame in frames(route) {
                let trace = recorder.begin()!; frame.trace = trace
                recorder.mark(trace, .engineBegin)
                let effects = engine.process(frame, interceptionReady: true, observe: { recorder.engine(trace, $0) }, profile: { resolved })
                recorder.mark(trace, .engineEnd, contact: engine.contactID)
                for effect in effects {
                    if case .begin = effect { recorder.mark(trace, .ready, contact: engine.contactID, route: route) }
                    if case .finish(let completion) = effect { terminal = trace; finish = completion }
                }
            }
            guard let trace = terminal, let completion = finish, completion.action != nil, completion.cancellationReason == nil else {
                if let trace = terminal { recorder.mark(trace, .decision, route: route, outcome: "invalidFixture") }
                failures += 1; print("Invalid fixture completion: \(route), action=\(finish?.action?.id ?? "nil")"); continue
            }
            recorder.mark(trace, .decision, contact: engine.contactID, route: route, outcome: index < 0 ? "warmup" : "action")
            let delivered: ActionResult = await withCheckedContinuation { (continuation: CheckedContinuation<ActionResult, Never>) in
                recorder.mark(trace, .mainQueued)
                DispatchQueue.main.async {
                    recorder.mark(trace, .mainStarted)
                    InteractionCompletionDelivery.finish(dismiss: {
                        if route == "dial" {
                            recorder.mark(trace, .dismissBegin)
                            DispatchQueue.main.asyncAfter(deadline: .now() + RingMotion.completionDelay) {
                                recorder.mark(trace, .dismissEnd)
                            }
                        }
                    }, execute: {
                        var context = ActionContext(frontmostPID: targetPID, frontmostBundleIdentifier: nil); context.latency = trace
                        executor.execute(completion.action!, context: context, valid: { true }) { result in continuation.resume(returning: result) }
                    })
                }
            }
            if delivered == .requested {
                if !(await awaitEffect(trace)) { failures += 1 }
            } else { failures += 1; targetLost = targetPID != nil }
        }
    }
    // Device-independent continuous probe: production mailbox/session, inert value provider.
    for route in ["volume", "brightness"] {
        let worker = ContinuousActionWorker(label: "probe." + route)
        var value: Float = 0.4
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            let driver = ContinuousActionDriver(worker: worker, minimumInterval: route == "volume" ? 1.0 / 30 : 1.0 / 60,
                start: {
                    ContinuousActionSession.start(action: .init(name: "Probe", icon: "speaker", configuration: route == "volume" ? .volume : .brightness),
                        provider: .init(read: { value }, write: { value = $0; return true })).mapError { .control($0) }
                }, valid: { true }, feedback: { _ in }, completion: { _ in done.resume() })
            Task { @MainActor in
                for i in 0..<count {
                    let trace = TriggerLatency.shared.begin()
                    TriggerLatency.shared.mark(trace, .decision, route: route, outcome: "continuous")
                    driver.submit(Double(i % 20) / 1000, trace: trace)
                    try? await Task.sleep(nanoseconds: 1_000_000)
                }
                driver.finish(commit: false)
            }
        }
    }
    var overhead: [[String: Double]] = []
    for block in 0..<6 {
        for enabled in block % 2 == 0 ? [false, true] : [true, false] {
            let sample = TriggerLatency(enabled: enabled, capacity: 10000)
            let start = ProcessInfo.processInfo.systemUptime
            for _ in 0..<2000 { let trace = sample.begin(); sample.mark(trace, .decision); sample.mark(trace, .submitted) }
            overhead.append(["enabled": enabled ? 1 : 0, "nsPerThreeEventTrace": (ProcessInfo.processInfo.systemUptime - start) * 1e9 / 2000])
        }
    }
    do {
        try JSONSerialization.data(withJSONObject: overhead).write(to: output.deletingLastPathComponent().appendingPathComponent("collector-overhead.json"))
        try recorder.export(to: output)
    } catch { print("Export failed: \(error)"); exit(1) }
    print("Synthetic Engine + completion/adapter fixture: \(count) samples/route; failures=\(failures). No hardware/production queue or visible-frame claim.")
    exit(failures == 0 ? 0 : 1)
}
app.run()
