import Foundation
import CryptoKit

/// The Preview producer owns fixture readiness; the shared runner owns publication.
func recordCaptureEvidence(name: String, directory: URL, locale: String,
                           renderer: String, checks: [String], expectedState: [String: Any] = [:]) throws {
    let image = directory.appendingPathComponent(name + ".png")
    let digest = SHA256.hash(data: try Data(contentsOf: image)).map { String(format: "%02x", $0) }.joined()
    let file = directory.appendingPathComponent("capture-evidence.json")
    var report: [String: Any] = ["schemaVersion": 1, "complete": false, "expectedCount": 0, "images": [[String: Any]]()]
    if FileManager.default.fileExists(atPath: file.path) {
        report = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
    }
    var images = report["images"] as! [[String: Any]]
    var row: [String: Any] = [:]
    row["path"] = name + ".png"
    row["sha256"] = digest
    row["scenario"] = name
    row["locale"] = locale.replacingOccurrences(of: "_", with: "-")
    row["renderer"] = renderer
    let appearance = CommandLine.arguments.contains("--dark") ? "dark" :
        (CommandLine.arguments.contains("--light") ? "light" : "system")
    row["appearance"] = appearance
    row["expectedState"] = expectedState.isEmpty ? ["fixture": name] : expectedState
    let passedChecks = checks.map { ["name": $0, "status": "passed"] }
    row["readiness"] = ["status": "passed", "checks": passedChecks]
    if expectedState["countdown"] != nil {
        row["comparisonGroup"] = "countdown-" + locale + "-" + String(describing: row["appearance"]!)
    }
    images.append(row)
    report["images"] = images
    try JSONSerialization.data(withJSONObject: report, options: [.sortedKeys]).write(to: file, options: .atomic)
}

func finishCaptureEvidence() {
#if RING_PREVIEW
    let output: String
    if let index = CommandLine.arguments.firstIndex(of: "--capture-dir"), CommandLine.arguments.indices.contains(index + 1) {
        output = CommandLine.arguments[index + 1]
    } else if let directory = CommandLine.arguments.dropFirst().first, !directory.hasPrefix("--") {
        output = directory
    } else { return }
    let file = URL(fileURLWithPath: output).appendingPathComponent("capture-evidence.json")
#else
    guard let index = CommandLine.arguments.firstIndex(of: "--capture-dir"),
          CommandLine.arguments.indices.contains(index + 1) else { return }
    let file = URL(fileURLWithPath: CommandLine.arguments[index + 1]).appendingPathComponent("capture-evidence.json")
#endif
    do {
        var report = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
        let images = report["images"] as! [[String: Any]]
        let count = images.count
#if EDGE_PREVIEW || RING_PREVIEW
        let templateCenterFrames = 0
        let libraryFlowFrames = 0
        let packageUXFrames = 0
        let packageWorkspaceFrames = 0 // This minimal graph does not contain the Settings workspace.
#else
        let packageUXFrames = SpiraLanguagePolicy.supportedIdentifiers.count + TwoTabCanvasRoute.packageRoutes.count + 6
        let libraryFlowFrames = 7 * (CommandLine.arguments.contains("--capture-language") ? 1 : SpiraLanguagePolicy.supportedIdentifiers.count)
        let templateCenterFrames = 10 * SpiraLanguagePolicy.supportedIdentifiers.count
        let packageWorkspaceFrames = (TwoTabCanvasRoute.packageRoutes.count + 1) *
            (CommandLine.arguments.contains("--capture-language") ? 1 : SpiraLanguagePolicy.supportedIdentifiers.count)
#endif
#if RING_PREVIEW
        let expected = CommandLine.arguments.contains("--capture-dir") ? 3 :
            (CommandLine.arguments.contains("--transition") ? 9 : 5)
#else
        let expected = CommandLine.arguments.contains("--local-input-only") ? 32 :
            CommandLine.arguments.contains("--appearance-only") ? 8 :
            CommandLine.arguments.contains("--language-options-only") ? 8 :
            (CommandLine.arguments.contains("--app-profile-list-only") || CommandLine.arguments.contains("--fresh-workspace-only")) ? 1 :
            CommandLine.arguments.contains("--dial-tab-switch-only") ? 2 :
            CommandLine.arguments.contains("--settings-only") ? 1 :
            CommandLine.arguments.contains("--cli-only") ? 2 :
            CommandLine.arguments.contains("--review-surface-comparison-only") ? 6 :
            CommandLine.arguments.contains("--placement-picker-comparison-only") ? 4 :
            CommandLine.arguments.contains("--gesture-review-comparison-only") ? 4 :
            CommandLine.arguments.contains("--library-flow-only") ? libraryFlowFrames :
            CommandLine.arguments.contains("--package-ux-only") ? packageUXFrames :
            CommandLine.arguments.contains("--windows-package-only") ? 1 :
            CommandLine.arguments.contains("--two-tab-only") ? packageWorkspaceFrames :
            CommandLine.arguments.contains("--gesture-layers-only") ? 51 :
            CommandLine.arguments.contains("--action-presets-only") ? 27 :
            CommandLine.arguments.contains("--template-center-only") ? templateCenterFrames :
            CommandLine.arguments.contains("--action-library-only") ? 21 :
            CommandLine.arguments.contains("--all") ? 11 :
            (CommandLine.arguments.contains("--continuous-only") ? 2 : count)
#endif
        guard count == expected, count > 0 else { throw CocoaError(.coderInvalidValue) }
        report["expectedCount"] = expected
        report["complete"] = true
        try JSONSerialization.data(withJSONObject: report, options: [.sortedKeys]).write(to: file, options: .atomic)
    } catch {
        fputs("Capture evidence is incomplete: \(error)\n", stderr)
        exit(1)
    }
}
