import AppKit
import SwiftUI

final class PreviewPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// Controlled backdrop avoids including the user's open documents in comparisons.
struct SampleBackdrop: View {
    let dark: Bool
    var body: some View {
        ZStack {
            Color(nsColor: NSColor(calibratedWhite: dark ? 0.11 : 0.93, alpha: 1))
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Image(systemName: "square.grid.2x2").font(.title2)
                    Text("Workspace").font(.title2.weight(.semibold))
                    Spacer()
                    Image(systemName: "magnifyingglass")
                }
                HStack(spacing: 14) {
                    ForEach(0..<3) { i in
                        RoundedRectangle(cornerRadius: 12)
                            .fill([Color.blue, Color.orange, Color.teal][i].opacity(0.75))
                            .frame(height: 72)
                            .overlay(Text(["Design", "Research", "Projects"][i]).foregroundStyle(.white))
                    }
                }
                ForEach(0..<7) { i in
                    HStack(spacing: 14) {
                        Image(systemName: "doc.text").foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(["Notes and ideas", "Interaction studies", "This week's projects"][i % 3])
                                .font(.system(size: 15, weight: .medium))
                            Text("A clear workspace for the things you are working on.")
                                .font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("Today").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Divider()
                }
            }.padding(28)
        }
        .preferredColorScheme(dark ? .dark : .light)
    }
}

// Inert localization snapshots use only demo values and the shared ring view.
if let index = CommandLine.arguments.firstIndex(of: "--capture-dir"), CommandLine.arguments.indices.contains(index + 1) {
    _ = NSApplication.shared
    let directory = URL(fileURLWithPath: CommandLine.arguments[index + 1])
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for (name, selection) in [("cancel", Optional<Int>.none), ("finder", Optional(0)), ("debug", Optional(2))] {
        let model = CommandRingPreviewFixtures.model()
        model.presentation.selectedIndex = selection
        model.presentation.debugMode = name == "debug"
        let host = NSHostingView(rootView: CommandRingView(model: model)
            .environment(\.locale, LocalizationContext.locale)
            .preferredColorScheme(CommandLine.arguments.contains("--dark") ? .dark : .light)
            .background(Color(nsColor: .windowBackgroundColor)))
        host.frame = NSRect(x: 0, y: 0, width: BubbleLayout.panelSide, height: BubbleLayout.panelSide)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.isReleasedWhenClosed = false
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { fatalError("Cannot render ring") }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name + ".png"))
        try recordCaptureEvidence(name: name, directory: directory, locale: LocalizationContext.locale.identifier,
            renderer: "hostingBitmap", checks: ["hostLayoutSettled", "bitmapProduced"],
            expectedState: ["fixture": name, "selectedIndex": selection ?? -1, "debugMode": name == "debug"])
        window.contentView = nil
        window.close()
    }
    finishCaptureEvidence()
    print("Captured three inert ring views in \(LocalizationContext.locale.identifier)")
    exit(0)
}

guard let output = CommandLine.arguments.dropFirst().first, !output.hasPrefix("--") else {
    print("Choose an existing output directory or --capture-dir DIRECTORY. No default capture or panels.")
    exit(0)
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let dark = CommandLine.arguments.contains("--dark")
let screen = NSScreen.main!
let backgroundFrame = NSRect(x: screen.frame.midX - 320, y: screen.frame.midY - 280,
                             width: 640, height: 560)
let backdrop = PreviewPanel(contentRect: backgroundFrame, styleMask: [.borderless],
                            backing: .buffered, defer: false)
backdrop.level = .floating
backdrop.hidesOnDeactivate = false
backdrop.isOpaque = true
backdrop.backgroundColor = .white
backdrop.contentView = NSHostingView(rootView: SampleBackdrop(dark: dark))
backdrop.orderFrontRegardless()
let model = CommandRingPreviewFixtures.model()
model.presentation = CommandRingPreviewFixtures.presentation(travel: 0.6, debugMode: true)
let panel = PreviewPanel(contentRect: NSRect(x: backgroundFrame.midX - 300,
                                            y: backgroundFrame.midY - 300,
                                            width: 600, height: 600),
                         styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: false)
panel.level = .statusBar
panel.hidesOnDeactivate = false
panel.isOpaque = false
panel.backgroundColor = .clear
panel.hasShadow = false
panel.ignoresMouseEvents = true
panel.contentView = NSHostingView(rootView: CommandRingView(model: model).preferredColorScheme(dark ? .dark : .light))

// Retain asynchronous capture processes without blocking SwiftUI's render loop.
var activeCaptures: [Process] = []
var completedCaptures: Set<String> = []
func capture(_ name: String, completion: (() -> Void)? = nil) {
    let rect = "\(Int(backgroundFrame.minX)),\(Int(screen.frame.maxY - backgroundFrame.maxY)),640,560"
    let path = "\(output)/\(name)\(dark ? "-dark" : "").png"
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    task.arguments = ["-x", "-R", rect, path]
    func validate(_ finished: Process) {
        guard finished.terminationStatus == 0, FileManager.default.fileExists(atPath: path) else {
            fatalError("Screenshot capture failed: \(name)")
        }
        guard backdrop.isVisible else { fatalError("Ring backdrop disappeared during capture") }
        do {
            try recordCaptureEvidence(name: name + (dark ? "-dark" : ""),
                directory: URL(fileURLWithPath: output), locale: LocalizationContext.locale.identifier,
                renderer: "nativePreviewRegion", checks: ["backdropWindowVisible", "nativeCaptureExited", "frameProduced"],
                expectedState: ["fixture": name, "appearance": model.appearance.rawValue])
            completedCaptures.insert(name)
        } catch { fatalError("Ring frame evidence failed: \(error)") }
    }
    if let completion {
        activeCaptures.append(task)
        task.terminationHandler = { finished in
            DispatchQueue.main.async {
                validate(finished)
                activeCaptures.removeAll { $0 === finished }
                completion()
            }
        }
    }
    do { try task.run() } catch { fatalError("Cannot start screenshot capture: \(error)") }
    if completion == nil { task.waitUntilExit(); validate(task) }
}
if CommandLine.arguments.contains("--transition") {
    if let index = CommandLine.arguments.firstIndex(of: "--appearance") {
        guard CommandLine.arguments.indices.contains(index + 1),
              let appearance = RingAppearance(rawValue: CommandLine.arguments[index + 1]) else {
            fatalError("Choose --appearance compact, balanced, or relaxed")
        }
        model.appearance = appearance
    }
    model.presentation.debugMode = false
    model.presentation = CommandRingPreviewFixtures.presentation(travel: 0)
    panel.orderFrontRegardless()
    var transitionStart: Date?
    var timings: [[String: Any]] = []
    var capturedFrames = 0
    // Warm screenshot capture first; its startup cost must not consume the animation window.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
        capture("00-neutral") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                transitionStart = Date()
                model.presentation = CommandRingPreviewFixtures.presentation(travel: 0.8)
                for (index, offset) in [0.02, 0.06, 0.10, 0.16, 0.24, 0.34, 0.50, 0.80].enumerated() {
                    DispatchQueue.main.asyncAfter(deadline: .now() + offset) {
                        let name = String(format: "%02d-%03dms", index + 1, Int(offset * 1000))
                        timings.append(["frame": name, "scheduledSeconds": offset,
                                        "observedSeconds": Date().timeIntervalSince(transitionStart!)])
                        capture(name) { capturedFrames += 1 }
                    }
                }
            }
        }
    }
    let deadline = Date().addingTimeInterval(30)
    while capturedFrames < 8 && Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    }
    guard capturedFrames == 8 else { fatalError("Incomplete transition capture: \(capturedFrames) of 8 frames") }
    let data = try JSONSerialization.data(withJSONObject: timings, options: [.prettyPrinted, .sortedKeys])
    try data.write(to: URL(fileURLWithPath: output).appendingPathComponent("timings.json"))
    finishCaptureEvidence()
    panel.orderOut(nil); backdrop.orderOut(nil)
    print("Captured Dial selection transition: \(output)")
    exit(0)
}

DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { capture("00-background") }
for (index, style) in RingAppearance.allCases.enumerated() {
    let start = 0.9 + Double(index) * 1.1
    DispatchQueue.main.asyncAfter(deadline: .now() + start) {
        model.appearance = style
        panel.orderFrontRegardless()
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + start + 0.75) {
        capture("\(["A", "B", "C"][index])-\(style.rawValue)")
    }
}
DispatchQueue.main.asyncAfter(deadline: .now() + 4.4) {
    model.appearance = .balanced
    model.presentation.debugMode = false
}
DispatchQueue.main.asyncAfter(deadline: .now() + 4.9) { capture("B-normal") }
let expectedCaptures: Set<String> = ["00-background", "A-compact", "B-balanced", "C-relaxed", "B-normal"]
let captureDeadline = Date().addingTimeInterval(30)
while completedCaptures != expectedCaptures && Date() < captureDeadline {
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
}
guard completedCaptures == expectedCaptures else { fatalError("Incomplete Ring capture: \(completedCaptures)") }
finishCaptureEvidence()
panel.orderOut(nil)
backdrop.orderOut(nil)
