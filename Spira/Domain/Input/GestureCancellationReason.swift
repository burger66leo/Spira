/// Why a contact stopped without committing its selected action.
enum GestureCancellationReason: String, Codable, Equatable {
    case applicationChanged
    case pinch, scroll, click, extraFinger, contactChanged, frameGap, timeout
    case tapMoved, tapExpired, outsideTrigger, releasedBeforeArming
    case movedBeforeArming, wrongAxis, wrongDirection, missingAction
    case executionFailed
    case interceptionUnavailable, executionDisabled, inputSessionReset, shutdown, handoff
}
