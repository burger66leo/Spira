import Foundation

/// Compiled without DEBUG by the shipping-isolation check; does not launch the App or access storage.
@main struct ReleaseEnvironmentProbe {
    static func main() {
        let allowsExternalControl = RuntimeEnvironment.allowsExternalControl(
            arguments: CommandLine.arguments, debugBuild: false, previewHost: RuntimeEnvironment.isPreviewHost
        )
        guard !allowsExternalControl else { fatalError("External control entered Release") }
        print("Non-Debug runtime ignores external control arguments")
    }
}
