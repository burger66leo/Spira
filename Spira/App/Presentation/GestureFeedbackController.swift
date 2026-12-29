import AppKit
import SwiftUI
import SpiraExtensionKit

@MainActor final class GestureFeedbackController {
    private let host = FeedbackPanelHost()
    private var backdrop = FeedbackBackdropStyle.standard
    private let state = GestureFeedbackState()
    private var anchor: CGPoint?
    private let windowPreview = NativeWindowDestinationController()
    private var previewKey: WindowPreviewKey?
    private var previewRevision = UUID()
    private var previewPending = false
    private var previewResolved = false
    private var previewRefreshAt = 0.0
    private var restoreDetail: LocalizedStringResource?
    private struct WindowPreviewKey: Equatable {
        let capture: UUID
        let command: NativeWindowRequest
    }
    var isShowing: Bool { host.isVisible }

    func update(_ track: TrackInteractionPresentation, capture: NativeWindowCapture? = nil,
                valid: @escaping () -> Bool = { false }) {
        state.track = track
        if let tier = track.requestedStage {
            state.detail = String(localized: ShuttleCommand.requestedTierResource(tier))
        }
        show()
        updateWindowPreview(track, capture: capture, valid: valid)
    }
    func setDetail(_ value: String) { if state.detail != value { state.detail = value } }
    func hide() {
        clearWindowPreview()
        host.hide(); anchor = nil
        state.detail = nil; state.track = nil
    }
    private func clearWindowPreview(hideDestination: Bool = true) {
        previewRevision = UUID(); previewKey = nil
        previewPending = false; previewResolved = false; restoreDetail = nil
        if hideDestination { windowPreview.hide() }
    }
    private func updateWindowPreview(_ track: TrackInteractionPresentation, capture: NativeWindowCapture?,
                                     valid: @escaping () -> Bool) {
        guard !track.stages.isEmpty, track.selectedStage != 0,
              let command = track.action?.configuration.nativeWindowRequest, let capture, valid() else {
            clearWindowPreview()
            if !track.stages.isEmpty { state.detail = nil }
            return
        }
        let key = WindowPreviewKey(capture: capture.id, command: command)
        if previewKey != key {
            // Preserve the visible footprint while the same captured window's new
            // destination resolves. Revision guards reject the previous request.
            let sameCapture = previewKey?.capture == key.capture
            clearWindowPreview(hideDestination: !sameCapture); previewKey = key; state.detail = nil
        }
        if let restoreDetail { state.detail = String(localized: restoreDetail) }
        guard !previewPending, !previewResolved || ProcessInfo.processInfo.systemUptime >= previewRefreshAt else { return }
        previewPending = true
        let revision = previewRevision
        NativeWindowActionExecutor.shared.preview(command, capture: capture, valid: valid, debugModeEnabled: ActionLiveComposition.policy == .suppress) { [weak self] result in
            guard let self, self.previewRevision == revision, valid() else { return }
            self.previewPending = false
            switch result {
            case .deferred, .expired:
                // Retry while contact remains active; an expired footprint must not stay visible.
                if case .expired = result { self.windowPreview.hide() }
            case .exitFullScreen:
                self.previewResolved = true; self.previewRefreshAt = .infinity
                self.windowPreview.hide()
                self.restoreDetail = L10n.System.windowExitFullScreenPreview
                self.state.detail = String(localized: L10n.System.windowExitFullScreenPreview)
            case .unavailable, .noHistory:
                self.previewResolved = true; self.previewRefreshAt = .infinity
                self.windowPreview.hide()
                if case .noHistory = result {
                    self.restoreDetail = L10n.System.windowNoHistory
                    self.state.detail = String(localized: L10n.System.windowNoHistory)
                }
            case .destination(let destination):
                self.previewResolved = true
                self.previewRefreshAt = ProcessInfo.processInfo.systemUptime + 0.2
                self.windowPreview.show(axFrame: destination)
                if command.command == .restore {
                    self.restoreDetail = L10n.System.windowRestorePreview
                    self.state.detail = String(localized: L10n.System.windowRestorePreview)
                }
                if command.command == .enterFullScreen {
                    self.restoreDetail = L10n.System.windowFullScreenPreview
                    self.state.detail = String(localized: L10n.System.windowFullScreenPreview)
                }
            }
        }
    }

    private func show() {
        if anchor == nil { anchor = NSEvent.mouseLocation }
        let pointer = anchor!
        let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .zero
        host.show(plan: state.plan(backdrop: backdrop), anchor: .interaction(pointer, keepForegroundVisible: true),
            visibleFrame: visible, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            contentIdentity: ObjectIdentifier(state), content: AnyView(AppAppearanceScope(appearanceOverride: FloatingFeedbackStyle.colorScheme) { GestureFeedbackView(state: state, backdrop: backdrop) }))
    }
}
