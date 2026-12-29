import SwiftUI

enum SpiraGestureMode { case trackpad, dial }

/// The central canvas previews the selected input; Detail owns configuration controls.
struct GestureWorkspaceContent: View {
    let mode: SpiraGestureMode
    let gestures: [GestureBinding]
    let selection: GestureBinding?
    let stage: GestureStageSelection?
    let dialActions: [SpiraAction]
    let onSelect: (String) -> Void
    let onSelectDial: () -> Void
    var isDialEnabled = true
    var onSelectStage: (GestureStageSelection?) -> Void = { _ in }
    var actions: [SpiraAction] = []
    var onSelectDialAction: (String?) -> Void = { _ in }

    var body: some View {
        TrackpadConfigurationView(gestures: gestures,
            selection: mode == .trackpad ? selection : nil, stage: stage,
            select: { onSelect($0.id) }, dialActions: dialActions,
            isDialSelected: mode == .dial, isDialEnabled: isDialEnabled,
            selectStage: onSelectStage, selectDial: onSelectDial, actions: actions, selectDialAction: onSelectDialAction)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }
}
