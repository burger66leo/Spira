import Foundation

extension GestureBinding {
    var behaviorTitle: LocalizedStringResource { hasAuthoringConstraints ? L10n.Settings.behaviorTemplate : L10n.Settings.custom }
    var behaviorSummary: LocalizedStringResource { L10n.Settings.customBehaviorHelp }
}
