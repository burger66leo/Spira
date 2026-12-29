// Shared permission presentation reads the same readiness snapshot as onboarding.
extension OnboardingFeatureModel: SettingsAccessProviding {
    var inputMonitoring: Bool { status.inputMonitoring }
    var accessibility: Bool { status.accessibility }
    var eventTapRunning: Bool { status.eventTapRunning }
    var touchInputRunning: Bool { status.hasReceivedFrame }
}
