import Foundation
import SpiraExtensionKit

/// Required editor operations bound to one profile and gesture by feature composition.
struct GestureEditorCommands {
    let onSourceChange: (GestureSourceChangeDraft) async -> Bool
    let onEditAction: (String) -> Void
    let onBindSlot: (String, String) async -> Bool
    let onComposeAction: (ActionPlacement.Slot, GestureStartRegion) -> Void
    let onComposeTap: (GestureBinding) -> Void
    let onProfileMode: (ProfileGestureMode) -> Void
}
