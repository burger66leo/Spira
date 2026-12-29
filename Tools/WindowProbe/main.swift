import AppKit
import ApplicationServices
import SpiraExtensionKit

// Explicit developer fixture. The target is a separate, owned process so AX enters
// the target AppKit main thread, exactly as it does for ordinary external applications.
if CommandLine.arguments.count == 2, CommandLine.arguments[1] == "--fixture-child" {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    var windows: [NSWindow] = []
    for title in ["Spira AX fixture A", "Spira AX fixture B"] {
        let window = NSWindow(contentRect: CGRect(x: 120, y: 150, width: 600, height: 480),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = title; window.isReleasedWhenClosed = false; windows.append(window)
    }
    windows[0].makeKeyAndOrderFront(nil); app.activate(ignoringOtherApps: true)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { FileHandle.standardOutput.write(Data("ready\n".utf8)) }
    DispatchQueue.global().async {
        var buffer = [UInt8](repeating: 0, count: 256)
        while true {
            let count = Darwin.read(STDIN_FILENO, &buffer, buffer.count)
            guard count > 0 else { break }
            let command = String(decoding: buffer.prefix(count), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.main.async {
                switch command {
                case "focus-first": windows[0].makeKeyAndOrderFront(nil)
                case "focus-second": windows[1].makeKeyAndOrderFront(nil)
                case "manual-move": windows[0].setFrame(CGRect(x: 160, y: 180, width: 550, height: 430), display: true)
                default: break
                }
                FileHandle.standardOutput.write(Data("ok\n".utf8))
            }
        }
        DispatchQueue.main.async { windows.forEach { $0.close() }; exit(0) }
    }
    app.run(); exit(0)
}
guard CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--report-dir" else {
    fputs("Usage: window-probe --report-dir /absolute/path\n", stderr); exit(2)
}
let reportRoot = URL(fileURLWithPath: CommandLine.arguments[2])
let app = NSApplication.shared
let priorApp = NSWorkspace.shared.frontmostApplication
let worker = DispatchQueue(label: "spira.window-probe")
// Worker-owned transport observations retain the exact reads used by production guards.
// Do not diagnose a failed operation by re-reading a focus that may already have recovered.
var accessObservations: [[String: Any]] = []
func observedAccess() -> NativeWindowAccess {
    let live = NativeWindowAccess.live { attribute, error in
        accessObservations.append(["t": ProcessInfo.processInfo.systemUptime, "readFailure": attribute, "error": error.rawValue])
    }
    var access = live
    access.foregroundPID = {
        let pid = live.foregroundPID()
        accessObservations.append(["t": ProcessInfo.processInfo.systemUptime, "read": "foregroundPID", "pid": pid ?? -1])
        return pid
    }
    access.focused = { pid in
        let target = live.focused(pid)
        accessObservations.append(["t": ProcessInfo.processInfo.systemUptime, "read": "focused", "pid": pid,
                                   "identity": target?.element.map { String(CFHash($0)) } ?? "unavailable"])
        return target
    }
    access.fullScreen = { target in
        let state = live.fullScreen(target)
        accessObservations.append(["t": ProcessInfo.processInfo.systemUptime, "read": "fullScreen", "state": state.map(String.init) ?? "unavailable"])
        return state
    }
    access.setFullScreen = { target, enabled in
        let success = live.setFullScreen(target, enabled)
        accessObservations.append(["t": ProcessInfo.processInfo.systemUptime, "write": "fullScreen", "enabled": enabled, "success": success])
        return success
    }
    return access
}
let engine = NativeWindowEngine(access: observedAccess())
var events: [[String: Any]] = []
let fixtureProcess = Process()
let input = Pipe(), output = Pipe()
fixtureProcess.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
fixtureProcess.arguments = ["--fixture-child"]
fixtureProcess.standardInput = input; fixtureProcess.standardOutput = output
func send(_ command: String) {
    input.fileHandleForWriting.write(Data((command + "\n").utf8))
    receive()
}
func receive() {
    var buffer = [UInt8](repeating: 0, count: 256)
    _ = Darwin.read(output.fileHandleForReading.fileDescriptor, &buffer, buffer.count)
}

@MainActor func finish(_ success: Bool, reason: String? = nil) -> Never {
    let report: [String: Any] = ["environment": "developer-command-owned-NSWindow-AX-fixture",
        "completed": success, "accessibility": AXIsProcessTrusted(), "events": events,
        "accessObservations": accessObservations,
        "reason": reason ?? "", "os": ProcessInfo.processInfo.operatingSystemVersionString,
        "limitations": ["No real gesture input", "No third-party window coverage", "No downloaded install/update", "No production memory budget"]]
    do {
        try FileManager.default.createDirectory(at: reportRoot, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            .write(to: reportRoot.appendingPathComponent("ax-fixture.json"), options: .atomic)
    } catch { fputs("Could not write probe evidence: \(error)\n", stderr) }
    try? input.fileHandleForWriting.close()
    if fixtureProcess.isRunning { fixtureProcess.terminate(); fixtureProcess.waitUntilExit() }
    priorApp?.activate(options: [])
    print(success ? "AX fixture passed." : "AX fixture failed: \(reason ?? "see evidence")")
    exit(success ? 0 : 1)
}

@MainActor func run() async {
    guard AXIsProcessTrusted() else { finish(false, reason: "Accessibility unavailable for developer command") }
    do { try fixtureProcess.run() }
    catch { finish(false, reason: "Fixture process failed to start: \(error)") }
    receive()
    let pid = fixtureProcess.processIdentifier, displays = NativeWindowAccess.displays()
    let captured: NativeWindowTarget? = await withCheckedContinuation { continuation in
        worker.async { continuation.resume(returning: engine.capture(pid: pid)) }
    }
    if captured == nil {
        let foreground: pid_t? = await withCheckedContinuation { continuation in
            worker.async { continuation.resume(returning: engine.access.foregroundPID()) }
        }
        let focused: NativeWindowTarget? = await withCheckedContinuation { continuation in
            worker.async { continuation.resume(returning: engine.access.focused(pid)) }
        }
        events.append(["scenario": "capture-diagnostics", "pid": pid, "foregroundPID": foreground ?? -1,
                       "launchDateAvailable": NSRunningApplication(processIdentifier: pid)?.launchDate != nil,
                       "focusedWindowAvailable": focused != nil])
    }
    guard let target = captured else { finish(false, reason: "Could not capture owned focused window") }
    let original: CGRect? = await withCheckedContinuation { continuation in
        worker.async { continuation.resume(returning: engine.access.frame(target)) }
    }
    guard let baseline = original else { finish(false, reason: "Could not read initial frame") }
    for command in ExtensionWindowCommand.allCases {
        let prediction: NativeWindowPreviewResult = await withCheckedContinuation { continuation in
            worker.async { continuation.resume(returning: engine.preview(.command(command), target: target, displays: displays, deadline: engine.clock() + NativeWindowEngine.previewTimeout, valid: { true })) }
        }
        let destination: CGRect?
        switch prediction {
        case .destination(let frame): destination = frame
        case .exitFullScreen where command == .exitFullScreen: destination = nil
        default: finish(false, reason: "Preview unavailable for \(command.rawValue)")
        }
        let before: CGRect? = await withCheckedContinuation { continuation in
            worker.async { continuation.resume(returning: engine.access.frame(target)) }
        }
        let result: NativeWindowEngine.Outcome = await withCheckedContinuation { continuation in
            worker.async { continuation.resume(returning: engine.execute(.command(command), target: target, displays: displays, deadline: engine.clock() + NativeWindowEngine.executionTimeout(.command(command)), valid: { true })) }
        }
        let frame: CGRect? = await withCheckedContinuation { continuation in
            worker.async { continuation.resume(returning: engine.access.frame(target)) }
        }
        events.append(["command": command.rawValue, "outcome": String(describing: result),
                       "preview": destination.map(NSStringFromRect) ?? "OS desktop restoration", "before": before.map(NSStringFromRect) ?? "unavailable",
                       "frame": frame.map(NSStringFromRect) ?? "unavailable"])
        guard command.isFullScreenTransition || frame.map({ WindowGeometry.matches($0, destination!) }) == true else {
            finish(false, reason: "Preview and placement disagree for \(command.rawValue)")
        }
        guard result == .success else { finish(false, reason: "Placement failed for \(command.rawValue)") }
        if command.isFullScreenTransition {
            let observed: Bool? = await withCheckedContinuation { continuation in
                worker.async { continuation.resume(returning: engine.access.fullScreen(target)) }
            }
            events.append(["scenario": "fullscreen-observed", "command": command.rawValue, "fullScreen": observed as Any])
            guard observed == (command == .enterFullScreen) else { finish(false, reason: "Fullscreen state disagrees with command") }
        }
    }
    let restored: CGRect? = await withCheckedContinuation { continuation in
        worker.async { continuation.resume(returning: engine.access.frame(target)) }
    }
    guard restored.map({ WindowGeometry.matches($0, baseline) }) == true else { finish(false, reason: "Restore did not match original") }
    for layout in [ExtensionWindowLayout(width: 0.65, horizontal: .right, margin: 16),
                   .init(width: 0.8, height: 0.85, horizontal: .center, margin: 16),
                   .init(width: 1, horizontal: .center, margin: 24)] {
        let request = NativeWindowRequest.layout(layout)
        let prediction: NativeWindowPreviewResult = await withCheckedContinuation { continuation in
            worker.async { continuation.resume(returning: engine.preview(request, target: target, displays: displays, deadline: engine.clock() + NativeWindowEngine.previewTimeout, valid: { true })) }
        }
        guard case .destination(let destination) = prediction else { finish(false, reason: "Custom layout prediction unavailable") }
        let outcome: NativeWindowEngine.Outcome = await withCheckedContinuation { continuation in
            worker.async { continuation.resume(returning: engine.execute(request, target: target, displays: displays, deadline: engine.clock() + NativeWindowEngine.executionTimeout(request), valid: { true })) }
        }
        let actual: CGRect? = await withCheckedContinuation { continuation in
            worker.async { continuation.resume(returning: engine.access.frame(target)) }
        }
        events.append(["scenario": "custom-layout", "width": layout.width, "height": layout.height, "margin": layout.margin,
                       "outcome": String(describing: outcome), "preview": NSStringFromRect(destination),
                       "frame": actual.map(NSStringFromRect) ?? "unavailable"])
        guard outcome == .success, actual.map({ WindowGeometry.matches($0, destination) }) == true else {
            finish(false, reason: "Custom layout preview and placement disagree")
        }
        let restored: NativeWindowEngine.Outcome = await withCheckedContinuation { continuation in
            worker.async { continuation.resume(returning: engine.execute(.command(.restore), target: target, displays: displays, deadline: engine.clock() + NativeWindowEngine.executionTimeout(.command(.restore)), valid: { true })) }
        }
        let restoredFrame: CGRect? = await withCheckedContinuation { continuation in
            worker.async { continuation.resume(returning: engine.access.frame(target)) }
        }
        guard restored == .success, restoredFrame.map({ WindowGeometry.matches($0, baseline) }) == true else {
            finish(false, reason: "Custom layout lost the restore baseline")
        }
    }
    // Repeated transitions exercise AX focus/read availability while Spaces animate.
    for cycle in 0..<3 {
        for command in [ExtensionWindowCommand.enterFullScreen, .exitFullScreen] {
            let outcome: NativeWindowEngine.Outcome = await withCheckedContinuation { continuation in
                worker.async { continuation.resume(returning: engine.execute(.command(command), target: target, displays: displays, deadline: engine.clock() + NativeWindowEngine.executionTimeout(.command(command)), valid: { true })) }
            }
            events.append(["scenario": "repeated-fullscreen", "cycle": cycle, "command": command.rawValue, "outcome": String(describing: outcome)])
            guard outcome == .success else { finish(false, reason: "Repeated fullscreen transition failed") }
        }
    }
    // Restore must leave an owned fullscreen Space and recover the original desktop frame.
    for command in [ExtensionWindowCommand.enterFullScreen, .enterFullScreen, .restore] {
        let outcome: NativeWindowEngine.Outcome = await withCheckedContinuation { continuation in
            worker.async { continuation.resume(returning: engine.execute(.command(command), target: target, displays: displays, deadline: engine.clock() + NativeWindowEngine.executionTimeout(.command(command)), valid: { true })) }
        }
        events.append(["scenario": "fullscreen-restore", "command": command.rawValue, "outcome": String(describing: outcome)])
        guard outcome == .success else { finish(false, reason: "Fullscreen restore sequence failed") }
    }
    let desktopAgain: CGRect? = await withCheckedContinuation { continuation in
        worker.async { continuation.resume(returning: engine.access.frame(target)) }
    }
    guard desktopAgain.map({ WindowGeometry.matches($0, baseline) }) == true else { finish(false, reason: "Fullscreen restore lost the desktop baseline") }
    for cycle in 0..<20 {
        for command in [ExtensionWindowCommand.leftHalf, .rightHalf, .restore] {
            let outcome: NativeWindowEngine.Outcome = await withCheckedContinuation { continuation in
                worker.async { continuation.resume(returning: engine.execute(.command(command), target: target, displays: displays, deadline: engine.clock() + NativeWindowEngine.executionTimeout(.command(command)), valid: { true })) }
            }
            if outcome != .success {
                let actual: CGRect? = await withCheckedContinuation { continuation in
                    worker.async { continuation.resume(returning: engine.access.frame(target)) }
                }
                events.append(["scenario": "repeat-failure", "cycle": cycle, "command": command.rawValue,
                               "outcome": String(describing: outcome), "frame": actual.map(NSStringFromRect) ?? "unavailable"])
                finish(false, reason: "Repeated placement/restore failed")
            }
        }
    }
    let retained: Int = await withCheckedContinuation { continuation in
        worker.async { continuation.resume(returning: engine.history.count) }
    }
    events.append(["scenario": "20-layout-restore-cycles", "historyEntriesAfterRestore": retained])
    guard retained == 0 else { finish(false, reason: "Restore history survived completed cycles") }
    send("focus-second")
    try? await Task.sleep(for: .milliseconds(100))
    let changed: NativeWindowEngine.Outcome = await withCheckedContinuation { continuation in
        worker.async { continuation.resume(returning: engine.execute(.command(.leftHalf), target: target, displays: displays, deadline: engine.clock() + NativeWindowEngine.executionTimeout(.command(.leftHalf)), valid: { true })) }
    }
    events.append(["scenario": "same-PID-focus-change", "outcome": String(describing: changed)])
    guard changed == .targetChanged else { finish(false, reason: "Focus change was not rejected") }
    send("focus-first")
    try? await Task.sleep(for: .milliseconds(100))
    let layout: NativeWindowEngine.Outcome = await withCheckedContinuation { continuation in
        worker.async { continuation.resume(returning: engine.execute(.command(.leftHalf), target: target, displays: displays, deadline: engine.clock() + NativeWindowEngine.executionTimeout(.command(.leftHalf)), valid: { true })) }
    }
    guard layout == .success else { finish(false, reason: "Layout before manual resize failed") }
    send("manual-move")
    let manual: NativeWindowEngine.Outcome = await withCheckedContinuation { continuation in
        worker.async { continuation.resume(returning: engine.execute(.command(.restore), target: target, displays: displays, deadline: engine.clock() + NativeWindowEngine.executionTimeout(.command(.restore)), valid: { true })) }
    }
    events.append(["scenario": "external-move", "outcome": String(describing: manual)])
    guard manual == .noHistory else { finish(false, reason: "External move was overwritten") }
    finish(true)
}

Task { @MainActor in await run() }
app.run()
