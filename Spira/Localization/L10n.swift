import Foundation
import Observation

/// Resource bundle belongs to the compiled target, including unhosted tests.
private final class LocalizationBundleToken: NSObject {}
/// Pure, injected language state. The live app owns persistence; Canvas and tests use memory.
@Observable final class LocalizationLanguageState {
    var languageIdentifier: String?
}

enum LocalizationContext {
    static let language = LocalizationLanguageState()
    static var bundle: Bundle { Bundle(for: LocalizationBundleToken.self) }
    static var systemLocale: Locale {
        Locale(identifier: SpiraLanguagePolicy.resolve(nil, preferredLanguages: Locale.preferredLanguages))
    }
    static var locale: Locale {
        Locale(identifier: SpiraLanguagePolicy.resolve(language.languageIdentifier, preferredLanguages: Locale.preferredLanguages))
    }
}

/// Typed, finite catalog access. Resolve only at final String boundaries.
enum L10n {
    enum Common {
        static var moreInformation: LocalizedStringResource {
            LocalizedStringResource("common.moreInformation", defaultValue: "More information", table: "Common", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var clearSearch: LocalizedStringResource {
            LocalizedStringResource("common.clearSearch", defaultValue: "Clear search", table: "Common", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var cancel: LocalizedStringResource {
            LocalizedStringResource("common.cancel", defaultValue: "Cancel", table: "Common", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var save: LocalizedStringResource {
            LocalizedStringResource("common.save", defaultValue: "Save", table: "Common", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var close: LocalizedStringResource {
            LocalizedStringResource("common.close", defaultValue: "Close", table: "Common", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var enabled: LocalizedStringResource {
            LocalizedStringResource("common.enabled", defaultValue: "Enabled", table: "Common", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var disabled: LocalizedStringResource {
            LocalizedStringResource("common.disabled", defaultValue: "Disabled", table: "Common", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var edit: LocalizedStringResource {
            LocalizedStringResource("common.edit", defaultValue: "Edit", table: "Common", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var off: LocalizedStringResource {
            LocalizedStringResource("common.off", defaultValue: "Off", table: "Common", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
    }
    enum Settings {

        static var addRequiredFile: LocalizedStringResource {
            LocalizedStringResource("settings.addRequiredFile", defaultValue: "Add required file", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var removeRequiredFile: LocalizedStringResource {
            LocalizedStringResource("settings.removeRequiredFile", defaultValue: "Remove required file", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var requiredFile: LocalizedStringResource {
            LocalizedStringResource("settings.requiredFile", defaultValue: "Required input file", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var localCommandPaths: LocalizedStringResource {
            LocalizedStringResource("settings.localCommandPaths", defaultValue: "Local command paths", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var localCommandPathsHelp: LocalizedStringResource {
            LocalizedStringResource("settings.localCommandPathsHelp", defaultValue: "Confirm the executable and required files on this Mac. Changes also update matching arguments in the selected commands. Review checks availability without running them.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var localDependenciesMissing: LocalizedStringResource {
            LocalizedStringResource("settings.localDependenciesMissing", defaultValue: "Local files are unavailable. Check these paths and try again.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var localCommandExecutable: LocalizedStringResource {
            LocalizedStringResource("settings.localCommandExecutable", defaultValue: "Executable", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var localCommandArguments: LocalizedStringResource {
            LocalizedStringResource("settings.localCommandArguments", defaultValue: "Arguments", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var addCommandArgument: LocalizedStringResource {
            LocalizedStringResource("settings.addCommandArgument", defaultValue: "Add argument", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var removeCommandArgument: LocalizedStringResource {
            LocalizedStringResource("settings.removeCommandArgument", defaultValue: "Remove argument", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var localCommandHelp: LocalizedStringResource {
            LocalizedStringResource("settings.localCommandHelp", defaultValue: "Runs the executable with these exact arguments. Review the program and every argument before applying an imported configuration.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var languageJapanese: LocalizedStringResource {
            LocalizedStringResource("settings.languageJapanese", defaultValue: "日本語", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var languageFrench: LocalizedStringResource {
            LocalizedStringResource("settings.languageFrench", defaultValue: "Français", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var languageItalian: LocalizedStringResource {
            LocalizedStringResource("settings.languageItalian", defaultValue: "Italiano", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var languageGerman: LocalizedStringResource {
            LocalizedStringResource("settings.languageGerman", defaultValue: "Deutsch", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var languageSpanish: LocalizedStringResource {
            LocalizedStringResource("settings.languageSpanish", defaultValue: "Español", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var convertToCustomGesture: LocalizedStringResource {
            LocalizedStringResource("settings.convertToCustomGesture", defaultValue: "Convert to custom", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var customGestureConfirmation: LocalizedStringResource {
            LocalizedStringResource("settings.customGestureConfirmation", defaultValue: "Convert to custom?", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var gestureTemplates: LocalizedStringResource {
            LocalizedStringResource("settings.gestureTemplates", defaultValue: "Gesture templates", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var gestureCommands: LocalizedStringResource {
            LocalizedStringResource("settings.gestureCommands", defaultValue: "Command assignments", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var changeGestureFunction: LocalizedStringResource {
            LocalizedStringResource("settings.changeGestureFunction", defaultValue: "Change function…", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var displayAndFeedback: LocalizedStringResource {
            LocalizedStringResource("settings.displayAndFeedback", defaultValue: "Display and feedback", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var editableCopyReviewHelp: LocalizedStringResource {
            LocalizedStringResource("settings.editableCopyReviewHelp", defaultValue: "Keep your current settings and edit freely.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var replaceGestureFunction: LocalizedStringResource {
            LocalizedStringResource("settings.replaceGestureFunction", defaultValue: "Replace gesture function", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var replaceGestureReviewHelp: LocalizedStringResource {
            LocalizedStringResource("settings.replaceGestureReviewHelp", defaultValue: "Replace only this edge with the selected template. Other edges and Dial settings stay unchanged.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var gestureDestinationScope: LocalizedStringResource {
            LocalizedStringResource("settings.gestureDestinationScope", defaultValue: "Only this edge in the selected App configuration changes.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var compatibleGestureSearch: LocalizedStringResource {
            LocalizedStringResource("settings.compatibleGestureSearch", defaultValue: "Search compatible gesture templates", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var libraryBrowseHelp: LocalizedStringResource {
            LocalizedStringResource("settings.libraryBrowseHelp", defaultValue: "Find a gesture, or configure several positions for an App.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var librarySearchAll: LocalizedStringResource {
            LocalizedStringResource("settings.librarySearchAll", defaultValue: "Search all content", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var libraryAppScope: LocalizedStringResource {
            LocalizedStringResource("settings.libraryAppScope", defaultValue: "App configuration · Multiple positions", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var libraryGestureScope: LocalizedStringResource {
            LocalizedStringResource("settings.libraryGestureScope", defaultValue: "Gesture template · One position", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var libraryBuiltIn: LocalizedStringResource {
            LocalizedStringResource("settings.libraryBuiltIn", defaultValue: "Built-in", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }



        static var confirmConfigurationApply: LocalizedStringResource {
            LocalizedStringResource("settings.confirmConfigurationApply", defaultValue: "Confirm apply", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var appConfigurationSelection: LocalizedStringResource {
            LocalizedStringResource("settings.appConfigurationSelection", defaultValue: "Choose what to apply", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var customGestureMethod: LocalizedStringResource {
            LocalizedStringResource("settings.customGestureMethod", defaultValue: "Build a custom gesture", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var interactionPresentation: LocalizedStringResource {
            LocalizedStringResource("settings.interactionPresentation", defaultValue: "Interaction display", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var presentationRegions: LocalizedStringResource {
            LocalizedStringResource("settings.presentationRegions", defaultValue: "Stage regions", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var presentationRail: LocalizedStringResource {
            LocalizedStringResource("settings.presentationRail", defaultValue: "Sliding rail", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var configurations: LocalizedStringResource {
            LocalizedStringResource("settings.appPresets", defaultValue: "Configurations", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var localInputRetained: LocalizedStringResource {
            LocalizedStringResource("settings.localInputRetained", defaultValue: "Local input preferences are retained.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var localInputRouteDefaults: LocalizedStringResource {
            LocalizedStringResource("settings.localInputRouteDefaults", defaultValue: "The new interaction uses its default sensitivity and safe zone.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var localInputIndependent: LocalizedStringResource {
            LocalizedStringResource("settings.localInputIndependent", defaultValue: "After confirmation, this App setting is independent of Global. Shared host preferences still apply.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var presetPreserveHelp: LocalizedStringResource {
            LocalizedStringResource("settings.presetPreserveHelp", defaultValue: "Only selected parts will be replaced. Your other settings stay unchanged.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var dialTemplateApply: LocalizedStringResource {
            LocalizedStringResource("settings.dialTemplateApply", defaultValue: "Apply", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func dialTemplateDestination(_ application: String) -> LocalizedStringResource {
            LocalizedStringResource("settings.dialTemplateDestination", defaultValue: "Apply to \(application)", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var dialTemplateReplace: LocalizedStringResource {
            LocalizedStringResource("settings.dialTemplateReplace", defaultValue: "Replace Dial", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func dialTemplateUse(_ template: String) -> LocalizedStringResource {
            LocalizedStringResource("settings.dialTemplateUse", defaultValue: "Use \(template)", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var presetNewProfile: LocalizedStringResource {
            LocalizedStringResource("settings.presetNewProfile", defaultValue: "An App profile will be created only when you confirm. Other edges will inherit Global.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var presetNoChanges: LocalizedStringResource {
            LocalizedStringResource("settings.presetNoChanges", defaultValue: "No changes to apply", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var presetReview: LocalizedStringResource {
            LocalizedStringResource("settings.presetReview", defaultValue: "Preview changes", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var presetDisabledHelp: LocalizedStringResource {
            LocalizedStringResource("settings.presetDisabledHelp", defaultValue: "Existing disabled settings stay disabled. You can enable them later in the App configuration.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var presetEmptyDial: LocalizedStringResource {
            LocalizedStringResource("settings.presetEmptyDial", defaultValue: "Empty Dial", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var inputSettings: LocalizedStringResource {
            LocalizedStringResource("settings.inputSettings", defaultValue: "Trigger settings", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var responseSettings: LocalizedStringResource {
            LocalizedStringResource("settings.responseSettings", defaultValue: "Operation feel", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shuttleOperation: LocalizedStringResource {
            LocalizedStringResource("settings.shuttleOperation", defaultValue: "Shuttle playback", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shuttleOperationHelp: LocalizedStringResource {
            LocalizedStringResource("settings.shuttleOperationHelp", defaultValue: "Slide from the contact point to change playback direction and speed. Return to neutral or lift to stop while the target app is in front.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var inputEdge: LocalizedStringResource {
            LocalizedStringResource("settings.inputEdge", defaultValue: "Edge contact", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var inputRotation: LocalizedStringResource {
            LocalizedStringResource("settings.inputRotation", defaultValue: "Two-finger rotation", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var motionOrigin: LocalizedStringResource {
            LocalizedStringResource("settings.motionOrigin", defaultValue: "Movement origin", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var originFixed: LocalizedStringResource {
            LocalizedStringResource("settings.originFixed", defaultValue: "Fixed position", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var originContact: LocalizedStringResource {
            LocalizedStringResource("settings.originContact", defaultValue: "Contact point", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shuttleReverseRole: LocalizedStringResource {
            LocalizedStringResource("settings.shuttleReverseRole", defaultValue: "Reverse", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shuttleStopRole: LocalizedStringResource {
            LocalizedStringResource("settings.shuttleStopRole", defaultValue: "Stop", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shuttleForwardRole: LocalizedStringResource {
            LocalizedStringResource("settings.shuttleForwardRole", defaultValue: "Forward", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var operationReview: LocalizedStringResource {
            LocalizedStringResource("settings.operationReview", defaultValue: "Review operation change", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var operationReviewHelp: LocalizedStringResource {
            LocalizedStringResource("settings.operationReviewHelp", defaultValue: "Review the operation and trigger coverage before saving. Switching operation types replaces their action assignments.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var resolveShuttleHelp: LocalizedStringResource {
            LocalizedStringResource("settings.resolveShuttleHelp", defaultValue: "Slide from the edge center to request reverse or forward playback at 1×, 2× or 4×. Return to neutral or lift to stop while Resolve remains in front. Uses the default J/K/L shortcuts.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var zoneSettings: LocalizedStringResource {
            LocalizedStringResource("settings.zoneSettings", defaultValue: "Zone settings", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var editActionSettings: LocalizedStringResource {
            LocalizedStringResource("settings.editActionSettings", defaultValue: "Edit action settings", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var dialRestoreScopeHelp: LocalizedStringResource {
            LocalizedStringResource("settings.dialRestoreScopeHelp", defaultValue: "Returning to global settings replaces this app’s action order and feedback with the global configuration.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var dialAppScopeHelp: LocalizedStringResource {
            LocalizedStringResource("settings.dialAppScopeHelp", defaultValue: "Actions and feedback are saved for this app. Other apps are unaffected.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var dialInheritedScopeHelp: LocalizedStringResource {
            LocalizedStringResource("settings.dialInheritedScopeHelp", defaultValue: "Follows global actions and feedback. Editing creates a separate configuration for this app.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var dialGlobalScopeHelp: LocalizedStringResource {
            LocalizedStringResource("settings.dialGlobalScopeHelp", defaultValue: "Apps that inherit global settings use this action order and feedback.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var globalScope: LocalizedStringResource {
            LocalizedStringResource("settings.globalScope", defaultValue: "Global", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var configurationScope: LocalizedStringResource {
            LocalizedStringResource("settings.configurationScope", defaultValue: "Settings scope", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var tapZoneLayout: LocalizedStringResource {
            LocalizedStringResource("settings.tapZoneLayout", defaultValue: "Tap layout", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var singleTapZone: LocalizedStringResource {
            LocalizedStringResource("settings.singleTapZone", defaultValue: "Single zone", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var multipleTapZones: LocalizedStringResource {
            LocalizedStringResource("settings.multipleTapZones", defaultValue: "Multiple zones", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var operationMethod: LocalizedStringResource {
            LocalizedStringResource("settings.operationMethod", defaultValue: "Interaction", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var operationStages: LocalizedStringResource {
            LocalizedStringResource("settings.operationStages", defaultValue: "Staged swipe", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var operationTap: LocalizedStringResource {
            LocalizedStringResource("settings.operationTap", defaultValue: "Tap", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var operationContinuous: LocalizedStringResource {
            LocalizedStringResource("settings.operationContinuous", defaultValue: "Continuous swipe", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var operationStagesHelp: LocalizedStringResource {
            LocalizedStringResource("settings.operationStagesHelp", defaultValue: "Slide to a zone, then release to execute its action.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var operationTapHelp: LocalizedStringResource {
            LocalizedStringResource("settings.operationTapHelp", defaultValue: "Tap and release in a zone to execute its action.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var operationContinuousHelp: LocalizedStringResource {
            LocalizedStringResource("settings.operationContinuousHelp", defaultValue: "Slide to adjust continuously; lift your finger to finish.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var operationChangeHelp: LocalizedStringResource {
            LocalizedStringResource("settings.operationChangeHelp", defaultValue: "Changing interaction resets its zones and effects. Tap settings are saved with the first action.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var gestureRecipeSource: LocalizedStringResource {
            LocalizedStringResource("settings.gestureRecipeSource", defaultValue: "Source and templates", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var makeCustomGestureCopy: LocalizedStringResource {
            LocalizedStringResource("settings.makeCustomGestureCopy", defaultValue: "Customize…", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var effectAction: LocalizedStringResource {
            LocalizedStringResource("settings.effectAction", defaultValue: "Action", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var createNewAction: LocalizedStringResource {
            LocalizedStringResource("settings.createNewAction", defaultValue: "Create new action", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var reuseActionSettings: LocalizedStringResource {
            LocalizedStringResource("settings.reuseActionSettings", defaultValue: "Reuse settings", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var chooseActionEffect: LocalizedStringResource {
            LocalizedStringResource("settings.chooseActionEffect", defaultValue: "Choose an action", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var myActionPresets: LocalizedStringResource {
            LocalizedStringResource("settings.myActionPresets", defaultValue: "My action presets", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var saveActionPreset: LocalizedStringResource {
            LocalizedStringResource("settings.saveActionPreset", defaultValue: "Save action preset", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var renameActionPreset: LocalizedStringResource {
            LocalizedStringResource("settings.renameActionPreset", defaultValue: "Rename action preset", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var deleteActionPreset: LocalizedStringResource {
            LocalizedStringResource("settings.deleteActionPreset", defaultValue: "Delete action preset", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var actionPresetOptions: LocalizedStringResource {
            LocalizedStringResource("settings.actionPresetOptions", defaultValue: "Action preset options", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var actionPresetDestination: LocalizedStringResource {
            LocalizedStringResource("settings.actionPresetDestination", defaultValue: "Save as new or update a preset", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var newActionPreset: LocalizedStringResource {
            LocalizedStringResource("settings.newActionPreset", defaultValue: "New action preset", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var searchActionPresets: LocalizedStringResource {
            LocalizedStringResource("settings.searchActionPresets", defaultValue: "Search action presets", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var noActionPresets: LocalizedStringResource {
            LocalizedStringResource("settings.noActionPresets", defaultValue: "No presets yet. Open an action’s settings and use the bookmark button to save one.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var actionPresetCopyHelp: LocalizedStringResource {
            LocalizedStringResource("settings.actionPresetCopyHelp", defaultValue: "Applying creates a local copy. Updating, renaming or deleting a preset does not change actions already applied.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var incompatibleActionPreset: LocalizedStringResource {
            LocalizedStringResource("settings.incompatibleActionPreset", defaultValue: "Not supported at this position", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var invalidActionPreset: LocalizedStringResource {
            LocalizedStringResource("settings.invalidActionPreset", defaultValue: "The action preset is invalid.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var templateHowTo: LocalizedStringResource {
            LocalizedStringResource("settings.templateHowTo", defaultValue: "How to use", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var templateCompatiblePositions: LocalizedStringResource {
            LocalizedStringResource("settings.templateCompatiblePositions", defaultValue: "Compatible positions", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var templateRegionAfterUse: LocalizedStringResource {
            LocalizedStringResource("settings.templateRegionAfterUse", defaultValue: "Choose the starting position after pressing Use template.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var templateWholeEdge: LocalizedStringResource {
            LocalizedStringResource("settings.templateWholeEdge", defaultValue: "Starts along the selected edge, excluding its corners. Choose the edge when applying.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var templateRelativeAxis: LocalizedStringResource {
            LocalizedStringResource("settings.templateRelativeAxis", defaultValue: "Directions follow the position you choose. Left/right is used here as an example.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var templateZoneMap: LocalizedStringResource {
            LocalizedStringResource("settings.templateZoneMap", defaultValue: "Zones and actions", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var templateNearToFar: LocalizedStringResource {
            LocalizedStringResource("settings.templateNearToFar", defaultValue: "Zones are listed from near to far in each direction. The diagram shows their order, not travel distance.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var templateStageInstruction: LocalizedStringResource {
            LocalizedStringResource("settings.templateStageInstruction", defaultValue: "Slide to a zone, then release to execute its action. Return to the cancel area before releasing to cancel.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var templateContinuousInstruction: LocalizedStringResource {
            LocalizedStringResource("settings.templateContinuousInstruction", defaultValue: "Slide to adjust continuously. Changes take effect while sliding; lift your finger to finish.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var templateTapInstruction: LocalizedStringResource {
            LocalizedStringResource("settings.templateTapInstruction", defaultValue: "Tap and release within a zone to execute its action. Percentages indicate positions along the gesture axis.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var templateDecrease: LocalizedStringResource {
            LocalizedStringResource("settings.templateDecrease", defaultValue: "Decrease", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var templateIncrease: LocalizedStringResource {
            LocalizedStringResource("settings.templateIncrease", defaultValue: "Increase", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var packageSourceReviewHelp: LocalizedStringResource {
            LocalizedStringResource("settings.packageSourceReviewHelp", defaultValue: "Applying content creates local settings. Updating the saved source keeps existing uses until you choose to replace them.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var changeActionFunction: LocalizedStringResource {
            LocalizedStringResource("settings.changeActionFunction", defaultValue: "Change function…", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var packageApplyConfiguration: LocalizedStringResource {
            LocalizedStringResource("settings.packageApplyConfiguration", defaultValue: "Apply Configuration…", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var packageConfigurationImportHelp: LocalizedStringResource {
            LocalizedStringResource("settings.packageConfigurationImportHelp", defaultValue: "App configurations can be reviewed and applied from the package page after import.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func packageRestrictedTo(_ application: String) -> LocalizedStringResource {
            LocalizedStringResource("settings.packageRestrictedTo", defaultValue: "Only in \(application)", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var applyDestination: LocalizedStringResource {
            LocalizedStringResource("settings.applyDestination", defaultValue: "Apply to", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var packageGuide: LocalizedStringResource {
            LocalizedStringResource("settings.packageGuide", defaultValue: "Package overview", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var packageInformation: LocalizedStringResource {
            LocalizedStringResource("settings.packageInformation", defaultValue: "Package information", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var packageOptions: LocalizedStringResource {
            LocalizedStringResource("settings.packageOptions", defaultValue: "Package options", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var packageIdentifier: LocalizedStringResource {
            LocalizedStringResource("settings.packageIdentifier", defaultValue: "Identifier", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var showInGestureSettings: LocalizedStringResource {
            LocalizedStringResource("settings.showInGestureSettings", defaultValue: "Show in Gesture Settings", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var packageTemplateVisibilityHelp: LocalizedStringResource {
            LocalizedStringResource("settings.packageTemplateVisibilityHelp", defaultValue: "Applied gestures keep working when a template is hidden.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }


        static var packageOperations: LocalizedStringResource {
            LocalizedStringResource("settings.packageOperations", defaultValue: "Available operations", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var packageImportHelp: LocalizedStringResource {
            LocalizedStringResource("settings.packageImportHelp", defaultValue: "Add this source to your library. Your personal settings stay unchanged.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var packageAlreadyImported: LocalizedStringResource {
            LocalizedStringResource("settings.packageAlreadyImported", defaultValue: "Already imported, no changes", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var packageSaveSource: LocalizedStringResource {
            LocalizedStringResource("settings.packageSaveSource", defaultValue: "Save source", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var packageSourcesEmpty: LocalizedStringResource {
            LocalizedStringResource("settings.packageSourcesEmpty", defaultValue: "No packages yet. Add a package to use its operations and gestures.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }


        static var packageUpdateSource: LocalizedStringResource {
            LocalizedStringResource("settings.packageUpdateSource", defaultValue: "Import newer version…", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var packageRemoveSource: LocalizedStringResource {
            LocalizedStringResource("settings.packageRemoveSource", defaultValue: "Remove package source?", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var packageKeepSettings: LocalizedStringResource {
            LocalizedStringResource("settings.packageKeepSettings", defaultValue: "Remove source, keep personal settings", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }


        static var packageRemovalHelp: LocalizedStringResource {
            LocalizedStringResource("settings.packageRemovalHelp", defaultValue: "Removing this source keeps all personal settings and their origin information. To delete personal operations or gestures, use their settings page.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var canvasDetailTab: LocalizedStringResource {
            LocalizedStringResource("settings.canvasDetailTab", defaultValue: "Detailed Settings", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var canvasGeneral: LocalizedStringResource {
            LocalizedStringResource("settings.canvasGeneral", defaultValue: "General", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var canvasGestureTab: LocalizedStringResource {
            LocalizedStringResource("settings.canvasGestureTab", defaultValue: "Gesture Settings", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }


        static var chooseTemplateApp: LocalizedStringResource {
            LocalizedStringResource("settings.chooseTemplateApp", defaultValue: "Choose App or Global", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var chooseTemplatePosition: LocalizedStringResource {
            LocalizedStringResource("settings.chooseTemplatePosition", defaultValue: "Choose a gesture position", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var reviewTemplateUse: LocalizedStringResource {
            LocalizedStringResource("settings.reviewTemplateUse", defaultValue: "Review template application", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var templateUseNotice: LocalizedStringResource {
            LocalizedStringResource("settings.templateUseNotice", defaultValue: "This replaces the behavior and trigger settings at this position, creating a local override when inherited. Other positions stay unchanged.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var beforeTemplateUse: LocalizedStringResource {
            LocalizedStringResource("settings.beforeTemplateUse", defaultValue: "Current settings", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var afterTemplateUse: LocalizedStringResource {
            LocalizedStringResource("settings.afterTemplateUse", defaultValue: "After applying", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var confirmTemplateUse: LocalizedStringResource {
            LocalizedStringResource("settings.confirmTemplateUse", defaultValue: "Apply template", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var noCompatibleTemplatePositions: LocalizedStringResource {
            LocalizedStringResource("settings.noCompatibleTemplatePositions", defaultValue: "No compatible gesture positions", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var customGesture: LocalizedStringResource {
            LocalizedStringResource("settings.customGesture", defaultValue: "Custom gesture", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static func selectedCount(_ count: Int) -> LocalizedStringResource {
            LocalizedStringResource("settings.selectedCount", defaultValue: "\(count) selected", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var actionOptions: LocalizedStringResource {
            LocalizedStringResource("settings.actionOptions", defaultValue: "Action options", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var localActionStale: LocalizedStringResource {
            LocalizedStringResource("settings.localActionStale", defaultValue: "These settings changed while you were editing. Reopen this position to continue.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var actionIdentitySettings: LocalizedStringResource {
            LocalizedStringResource("settings.actionIdentitySettings", defaultValue: "Name and availability", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var windowsCategory: LocalizedStringResource {
            LocalizedStringResource("settings.windowsCategory", defaultValue: "Windows", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var basicActions: LocalizedStringResource {
            LocalizedStringResource("settings.basicActions", defaultValue: "Basic actions", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var advancedActions: LocalizedStringResource {
            LocalizedStringResource("settings.advancedActions", defaultValue: "Advanced", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var searchFunctions: LocalizedStringResource {
            LocalizedStringResource("settings.searchFunctions", defaultValue: "Search functions", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var noMatchingFunctions: LocalizedStringResource {
            LocalizedStringResource("settings.noMatchingFunctions", defaultValue: "No matching functions", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var chooseFunction: LocalizedStringResource {
            LocalizedStringResource("settings.chooseFunction", defaultValue: "Choose a function", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var localActionHelp: LocalizedStringResource {
            LocalizedStringResource("settings.localActionHelp", defaultValue: "These settings belong to this position. Other positions keep their own settings.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var copyActionSettings: LocalizedStringResource {
            LocalizedStringResource("settings.copyActionSettings", defaultValue: "Copy settings from another position", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var removeLocalAction: LocalizedStringResource {
            LocalizedStringResource("settings.removeLocalAction", defaultValue: "Remove from this position", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var dialQuickConfiguration: LocalizedStringResource {
            LocalizedStringResource("settings.dialQuickConfiguration", defaultValue: "Batch add actions", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastConfiguration: LocalizedStringResource {
            LocalizedStringResource("settings.raycastConfiguration", defaultValue: "Raycast commands", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastDialHelp: LocalizedStringResource {
            LocalizedStringResource("settings.raycastDialHelp", defaultValue: "Choose up to five connected commands. Selection order becomes dial order. Applying replaces this Profile’s dial items; existing actions stay saved.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var noRaycastDialActions: LocalizedStringResource {
            LocalizedStringResource("settings.noRaycastDialActions", defaultValue: "Create a Raycast action and connect its command before selecting it.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var macOSShortcutTarget: LocalizedStringResource {
            LocalizedStringResource("settings.macOSShortcutTarget", defaultValue: "Shortcut", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var refreshShortcuts: LocalizedStringResource {
            LocalizedStringResource("settings.refreshShortcuts", defaultValue: "Refresh shortcuts", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var searchShortcuts: LocalizedStringResource {
            LocalizedStringResource("settings.searchShortcuts", defaultValue: "Search shortcuts", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var loadingShortcuts: LocalizedStringResource {
            LocalizedStringResource("settings.loadingShortcuts", defaultValue: "Loading shortcuts…", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var noMatchingShortcuts: LocalizedStringResource {
            LocalizedStringResource("settings.noMatchingShortcuts", defaultValue: "No matching shortcuts", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var noMacOSShortcut: LocalizedStringResource {
            LocalizedStringResource("settings.noMacOSShortcut", defaultValue: "Choose a shortcut", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var macOSShortcutHelp: LocalizedStringResource {
            LocalizedStringResource("settings.macOSShortcutHelp", defaultValue: "Select a shortcut from your library. If it is renamed or deleted, refresh and choose it again. Availability is controlled by the Profile above.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var favoriteApplications: LocalizedStringResource {
            LocalizedStringResource("settings.favoriteApplications", defaultValue: "Favorite apps", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var favoriteApplicationsHelp: LocalizedStringResource {
            LocalizedStringResource("settings.favoriteApplicationsHelp", defaultValue: "Choose up to five apps. Selection order becomes dial order. Applying replaces this Profile’s dial items; existing actions stay saved.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var applyDialConfiguration: LocalizedStringResource {
            LocalizedStringResource("settings.applyDialConfiguration", defaultValue: "Apply to this dial", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var loadingApplications: LocalizedStringResource {
            LocalizedStringResource("settings.loadingApplications", defaultValue: "Loading applications…", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var noMatchingApplications: LocalizedStringResource {
            LocalizedStringResource("settings.noMatchingApplications", defaultValue: "No matching applications", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var applicationTargetHelp: LocalizedStringResource {
            LocalizedStringResource("settings.applicationTargetHelp", defaultValue: "Opens the app or brings it to the foreground. Where this action is available is controlled by the Profile above.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var targetApplication: LocalizedStringResource {
            LocalizedStringResource("settings.targetApplication", defaultValue: "Target application", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var controlTarget: LocalizedStringResource {
            LocalizedStringResource("settings.controlTarget", defaultValue: "Control target", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var mainDisplay: LocalizedStringResource {
            LocalizedStringResource("settings.mainDisplay", defaultValue: "Main display", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var brightnessTargetHelp: LocalizedStringResource {
            LocalizedStringResource("settings.brightnessTargetHelp", defaultValue: "Captures the main display when the gesture starts. Changing the main display does not redirect an active gesture. Display support varies.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var globalProfile: LocalizedStringResource {
            LocalizedStringResource("settings.globalProfile", defaultValue: "Global", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var inheritGlobal: LocalizedStringResource {
            LocalizedStringResource("settings.inheritGlobal", defaultValue: "Inherit global", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var configurationSource: LocalizedStringResource {
            LocalizedStringResource("settings.configurationSource", defaultValue: "Configuration source", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var configurationGlobal: LocalizedStringResource {
            LocalizedStringResource("settings.configurationGlobal", defaultValue: "Global settings", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var configurationInherited: LocalizedStringResource {
            LocalizedStringResource("settings.configurationInherited", defaultValue: "Inherits Global", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var configurationApp: LocalizedStringResource {
            LocalizedStringResource("settings.configurationApp", defaultValue: "App override", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var authorPolicyLocked: LocalizedStringResource {
            LocalizedStringResource("settings.authorPolicyLocked", defaultValue: "Template structure locked", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var authorPolicyEditableCopy: LocalizedStringResource {
            LocalizedStringResource("settings.authorPolicyEditableCopy", defaultValue: "Editable copy of template", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var authorPolicyManual: LocalizedStringResource {
            LocalizedStringResource("settings.authorPolicyManual", defaultValue: "Custom gesture", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func inheritanceResumes(_ function: String) -> LocalizedStringResource {
            LocalizedStringResource("settings.inheritanceResumes", defaultValue: "Inherit Global to resume \(function).", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var inheritGestureHelp: LocalizedStringResource {
            LocalizedStringResource("settings.inheritGestureHelp", defaultValue: "Uses the global gesture. Choose Custom to edit it for this App.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var disabledGestureHelp: LocalizedStringResource {
            LocalizedStringResource("settings.disabledGestureHelp", defaultValue: "This gesture does not trigger in this App, including the global gesture.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var nativeWindowFocusHelp: LocalizedStringResource {
            LocalizedStringResource("settings.nativeWindowFocusHelp", defaultValue: "Release upward to fill the work area, farther to enter full screen. Downward exits full screen; farther restores the original position and size.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var nativeWindowHelp: LocalizedStringResource {
            LocalizedStringResource("settings.nativeWindowHelp", defaultValue: "Spira arranges the focused window. Allow Accessibility access in General settings.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var nativeWindowReady: LocalizedStringResource {
            LocalizedStringResource("settings.nativeWindowReady", defaultValue: "Accessibility access is available. Spira handles window placement.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var quitSpira: LocalizedStringResource {
            LocalizedStringResource("settings.quitSpira", defaultValue: "Quit Spira", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var settingsChanged: LocalizedStringResource {
            LocalizedStringResource("settings.settingsChanged", defaultValue: "Settings changed elsewhere. Review the latest values before trying again.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var writeOutcomeUnverified: LocalizedStringResource {
            LocalizedStringResource("settings.writeOutcomeUnverified", defaultValue: "The save result could not be verified. Check the saved settings before trying again.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var writeOutcomeUnknown: LocalizedStringResource {
            LocalizedStringResource("settings.writeOutcomeUnknown", defaultValue: "The save result is unknown. Review current settings before making another change.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var reviewLatestSettings: LocalizedStringResource {
            LocalizedStringResource("settings.reviewLatestSettings", defaultValue: "Review current settings", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var settingsConnectionLost: LocalizedStringResource {
            LocalizedStringResource("settings.settingsConnectionLost", defaultValue: "Spira is unavailable. Reopen Settings after restarting Spira.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var cliName: LocalizedStringResource {
            LocalizedStringResource("settings.cliName", defaultValue: "Spira CLI", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var cliSummary: LocalizedStringResource {
            LocalizedStringResource("settings.cliSummary", defaultValue: "Use Spira commands in Terminal.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var cliTryCommand: LocalizedStringResource {
            LocalizedStringResource("settings.cliTryCommand", defaultValue: "Try this command in Terminal.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var cliCopyCommand: LocalizedStringResource {
            LocalizedStringResource("settings.cliCopyCommand", defaultValue: "Copy command", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var cliCommandCopied: LocalizedStringResource {
            LocalizedStringResource("settings.cliCommandCopied", defaultValue: "Command copied", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var cliPathHelp: LocalizedStringResource {
            LocalizedStringResource("settings.cliPathHelp", defaultValue: "Command not found?", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var cliTools: LocalizedStringResource {
            LocalizedStringResource("settings.cliTools", defaultValue: "Command-line tools", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var cliNotInstalled: LocalizedStringResource {
            LocalizedStringResource("settings.cliNotInstalled", defaultValue: "Not installed", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var cliInstalled: LocalizedStringResource {
            LocalizedStringResource("settings.cliInstalled", defaultValue: "Installed", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var cliNeedsAttention: LocalizedStringResource {
            LocalizedStringResource("settings.cliNeedsAttention", defaultValue: "Needs attention", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var cliInstall: LocalizedStringResource {
            LocalizedStringResource("settings.cliInstall", defaultValue: "Install", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var cliRepair: LocalizedStringResource {
            LocalizedStringResource("settings.cliRepair", defaultValue: "Repair", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var cliInstallHelp: LocalizedStringResource {
            LocalizedStringResource("settings.cliInstallHelp", defaultValue: "Create the spira command in ~/.local/bin. No administrator access or shell profile changes.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var cliHomebrewHelp: LocalizedStringResource {
            LocalizedStringResource("settings.cliHomebrewHelp", defaultValue: "Managed by Homebrew. Use Homebrew to update or repair this entry.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var cliExternalHelp: LocalizedStringResource {
            LocalizedStringResource("settings.cliExternalHelp", defaultValue: "Managed externally. Spira will not replace this entry. Check its installer or the existing command.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var cliTerminalHelp: LocalizedStringResource {
            LocalizedStringResource("settings.cliTerminalHelp", defaultValue: "Open a terminal and run spira version. If the command is not found, add its directory to your shell’s PATH. Spira cannot verify a terminal’s PATH from this window.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var cliCopyPath: LocalizedStringResource {
            LocalizedStringResource("settings.cliCopyPath", defaultValue: "Copy PATH command (zsh/bash)", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var cliPathCopied: LocalizedStringResource {
            LocalizedStringResource("settings.cliPathCopied", defaultValue: "PATH command copied", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var cliFailure: LocalizedStringResource {
            LocalizedStringResource("settings.cliFailure", defaultValue: "Could not complete installation or verification. Check directory permissions, then reopen Settings.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var softwareUpdates: LocalizedStringResource {
            LocalizedStringResource("settings.softwareUpdates", defaultValue: "Software Updates", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var automaticUpdateChecks: LocalizedStringResource {
            LocalizedStringResource("settings.automaticUpdateChecks", defaultValue: "Automatically check for updates", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var automaticUpdateChecksHelp: LocalizedStringResource {
            LocalizedStringResource("settings.automaticUpdateChecksHelp", defaultValue: "Check periodically and notify you when an update is available.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var updatesUnavailable: LocalizedStringResource {
            LocalizedStringResource("settings.updatesUnavailable", defaultValue: "Update configuration is unavailable.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static func installedVersion(_ version: String) -> LocalizedStringResource {
            LocalizedStringResource("settings.installedVersion", defaultValue: "Version \(version)", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }


        static var extensionPackages: LocalizedStringResource {
            LocalizedStringResource("settings.extensionPackages", defaultValue: "Extensions", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var searchExtensionPackages: LocalizedStringResource {
            LocalizedStringResource("settings.searchExtensionPackages", defaultValue: "Search extensions", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func noExtensionPackageResults(_ query: String) -> LocalizedStringResource {
            LocalizedStringResource("settings.noExtensionPackageResults", defaultValue: "No packages match “\(query)”", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var edgeGestureSearchTerm: LocalizedStringResource {
            LocalizedStringResource("settings.edgeGestureSearchTerm", defaultValue: "Edge gesture", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var packageImported: LocalizedStringResource {
            LocalizedStringResource("settings.packageImported", defaultValue: "Imported", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var packageBundled: LocalizedStringResource {
            LocalizedStringResource("settings.packageBundled", defaultValue: "Built-in", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var localPackages: LocalizedStringResource {
            LocalizedStringResource("settings.localPackages", defaultValue: "Optional packages", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var packageAdded: LocalizedStringResource {
            LocalizedStringResource("settings.packageAdded", defaultValue: "Added", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var packageEmptyBrowse: LocalizedStringResource {
            LocalizedStringResource("settings.packageEmptyBrowse", defaultValue: "Choose an available package below or import a package file.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var packageEmptyImport: LocalizedStringResource {
            LocalizedStringResource("settings.packageEmptyImport", defaultValue: "Import a package file to get started.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var packageInstall: LocalizedStringResource {
            LocalizedStringResource("settings.packageInstall", defaultValue: "Add", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var packageUpdate: LocalizedStringResource {
            LocalizedStringResource("settings.packageUpdate", defaultValue: "Update package", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func packageUpdateAll(_ count: Int) -> LocalizedStringResource {
            let number = count.formatted(.number.locale(LocalizationContext.locale))
            return LocalizedStringResource("settings.packageUpdateAll", defaultValue: "Update all (\(number))", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var packageUpdateAvailable: LocalizedStringResource {
            LocalizedStringResource("settings.packageUpdateAvailable", defaultValue: "Update available", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var packageRemove: LocalizedStringResource {
            LocalizedStringResource("settings.packageRemove", defaultValue: "Remove package", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var packageLicense: LocalizedStringResource {
            LocalizedStringResource("settings.packageLicense", defaultValue: "License", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var triggerTap: LocalizedStringResource {
            LocalizedStringResource("settings.triggerTap", defaultValue: "Region tap", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var triggerCoverage: LocalizedStringResource {
            LocalizedStringResource("settings.triggerCoverage", defaultValue: "Start area", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var triggerSelectedRegion: LocalizedStringResource {
            LocalizedStringResource("settings.triggerSelectedRegion", defaultValue: "Selected region", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var triggerEntireEdge: LocalizedStringResource {
            LocalizedStringResource("settings.triggerEntireEdge", defaultValue: "Whole edge", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var triggerTapAction: LocalizedStringResource {
            LocalizedStringResource("settings.triggerTapAction", defaultValue: "Tap action", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var triggerTapZoneCount: LocalizedStringResource {
            LocalizedStringResource("settings.triggerTapZoneCount", defaultValue: "Tap regions", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var triggerMotionHelp: LocalizedStringResource {
            LocalizedStringResource("settings.triggerMotionHelp", defaultValue: "Hold, then slide from your touch point. Corners stay clear.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var triggerTapHelp: LocalizedStringResource {
            LocalizedStringResource("settings.triggerTapHelp", defaultValue: "Lift to execute. Moving or holding too long cancels.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var language: LocalizedStringResource {
            LocalizedStringResource("settings.language", defaultValue: "Language", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var languageAutomatic: LocalizedStringResource {
            LocalizedStringResource("settings.languageAutomatic", defaultValue: "Automatic", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var languageEnglish: LocalizedStringResource {
            LocalizedStringResource("settings.languageEnglish", defaultValue: "English", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var languageSimplifiedChinese: LocalizedStringResource {
            LocalizedStringResource("settings.languageSimplifiedChinese", defaultValue: "简体中文", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var languageTraditionalChinese: LocalizedStringResource {
            LocalizedStringResource("settings.languageTraditionalChinese", defaultValue: "繁體中文", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var colorMode: LocalizedStringResource {
            LocalizedStringResource("settings.colorMode", defaultValue: "Color Mode", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var appearanceAutomatic: LocalizedStringResource {
            LocalizedStringResource("settings.appearanceAutomatic", defaultValue: "Automatic", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var appearanceLight: LocalizedStringResource {
            LocalizedStringResource("settings.appearanceLight", defaultValue: "Light", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var appearanceDark: LocalizedStringResource {
            LocalizedStringResource("settings.appearanceDark", defaultValue: "Dark", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var dragAssistance: LocalizedStringResource {
            LocalizedStringResource("settings.dragAssistance", defaultValue: "Drag Assistance", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var threeFingerDragRelease: LocalizedStringResource {
            LocalizedStringResource("settings.threeFingerDragRelease", defaultValue: "Improve three-finger dragging", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var threeFingerDragReleaseHelp: LocalizedStringResource {
            LocalizedStringResource("settings.threeFingerDragReleaseHelp", defaultValue: "End a three-finger drag when all fingers leave the trackpad. Lifting and repositioning your fingers will no longer continue the same drag.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var threeFingerDragReleaseRequirements: LocalizedStringResource {
            LocalizedStringResource("settings.threeFingerDragReleaseRequirements", defaultValue: "Enable three-finger dragging in macOS Accessibility settings first. This plugin requires Spira’s input permissions.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var threeFingerDragReleaseCredit: LocalizedStringResource {
            LocalizedStringResource("settings.threeFingerDragReleaseCredit", defaultValue: "Inspired by 3FDragUnstuck · MIT license", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var showFingerTouches: LocalizedStringResource {
            LocalizedStringResource("settings.showFingerTouches", defaultValue: "Show Finger Touch Points", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var showFingerTouchesHelp: LocalizedStringResource {
            LocalizedStringResource("settings.showFingerTouchesHelp", defaultValue: "Show points at finger contact positions on the trackpad model.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var invalidGestureParameters: LocalizedStringResource {
            LocalizedStringResource("settings.invalidGestureParameters", defaultValue: "These settings are not valid for this gesture. Keep the entire start region on the trackpad.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var controlResponse: LocalizedStringResource {
            LocalizedStringResource("settings.controlResponse", defaultValue: "Adjustment speed", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var responseSlow: LocalizedStringResource {
            LocalizedStringResource("settings.responseSlow", defaultValue: "Slow", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var responseStandard: LocalizedStringResource {
            LocalizedStringResource("settings.responseStandard", defaultValue: "Standard", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var responseFast: LocalizedStringResource {
            LocalizedStringResource("settings.responseFast", defaultValue: "Fast", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var contentLibrary: LocalizedStringResource {
            LocalizedStringResource("settings.contentLibrary", defaultValue: "Content Library", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var behaviorSettings: LocalizedStringResource {
            LocalizedStringResource("settings.behaviorSettings", defaultValue: "Behavior settings", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var gestureActivation: LocalizedStringResource {
            LocalizedStringResource("settings.gestureActivation", defaultValue: "Trigger", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var gestureFeedback: LocalizedStringResource {
            LocalizedStringResource("settings.gestureFeedback", defaultValue: "Feedback", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var triggerAndFeedback: LocalizedStringResource {
            LocalizedStringResource("settings.triggerAndFeedback", defaultValue: "Trigger and feedback", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var behaviorTemplate: LocalizedStringResource {
            LocalizedStringResource("settings.behaviorTemplate", defaultValue: "Behavior template", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var categoryWindows: LocalizedStringResource {
            LocalizedStringResource("settings.categoryWindows", defaultValue: "Windows", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var categoryVolume: LocalizedStringResource {
            LocalizedStringResource("settings.categoryVolume", defaultValue: "Volume", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var categoryBrightness: LocalizedStringResource {
            LocalizedStringResource("settings.categoryBrightness", defaultValue: "Brightness", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var categoryAutomation: LocalizedStringResource {
            LocalizedStringResource("settings.categoryAutomation", defaultValue: "Automation", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var categoryCatalog: LocalizedStringResource {
            LocalizedStringResource("settings.categoryCatalog", defaultValue: "Categories", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var templateWindowSplit: LocalizedStringResource {
            LocalizedStringResource("settings.templateWindowSplit", defaultValue: "Left/right split", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var customBehaviorHelp: LocalizedStringResource {
            LocalizedStringResource("settings.customBehaviorHelp", defaultValue: "Choose what the gesture does and adjust its settings.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var templateUnavailableHelp: LocalizedStringResource {
            LocalizedStringResource("settings.templateUnavailableHelp", defaultValue: "The provider or template version is unavailable. Choose another template or keep this configuration for later.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var templateUnsupported: LocalizedStringResource {
            LocalizedStringResource("settings.templateUnsupported", defaultValue: "This template does not support this edge.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var noCompatibleTemplates: LocalizedStringResource {
            LocalizedStringResource("settings.noCompatibleTemplates", defaultValue: "No templates for this edge", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var applyTemplate: LocalizedStringResource {
            LocalizedStringResource("settings.applyTemplate", defaultValue: "Use template", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var back: LocalizedStringResource {
            LocalizedStringResource("settings.back", defaultValue: "Back", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var clearSelection: LocalizedStringResource {
            LocalizedStringResource("settings.clearSelection", defaultValue: "Clear selection", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var previewStage: LocalizedStringResource {
            LocalizedStringResource("settings.previewStage", defaultValue: "Preview stage", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var edgeInset: LocalizedStringResource {
            LocalizedStringResource("settings.edgeInset", defaultValue: "Edge inset (mm)", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var previewReduceMotion: LocalizedStringResource {
            LocalizedStringResource("settings.previewReduceMotion", defaultValue: "Reduce motion", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var resetDisplay: LocalizedStringResource {
            LocalizedStringResource("settings.resetDisplay", defaultValue: "Reset display", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var loadingModel: LocalizedStringResource {
            LocalizedStringResource("settings.loadingModel", defaultValue: "Preparing trackpad…", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var modelLoadFailed: LocalizedStringResource {
            LocalizedStringResource("settings.modelLoadFailed", defaultValue: "Could not load the trackpad", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var retryModel: LocalizedStringResource {
            LocalizedStringResource("settings.retryModel", defaultValue: "Try again", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var triggerRegion: LocalizedStringResource {
            LocalizedStringResource("settings.triggerRegion", defaultValue: "Start area", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var triggerSizeHelp: LocalizedStringResource {
            LocalizedStringResource("settings.triggerSizeHelp", defaultValue: "The highlighted area on the trackpad shows where this gesture starts.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var regionSmall: LocalizedStringResource {
            LocalizedStringResource("settings.regionSmall", defaultValue: "Small", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var regionMedium: LocalizedStringResource {
            LocalizedStringResource("settings.regionMedium", defaultValue: "Medium", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var regionLarge: LocalizedStringResource {
            LocalizedStringResource("settings.regionLarge", defaultValue: "Large", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var triggerDepth: LocalizedStringResource {
            LocalizedStringResource("settings.triggerDepth", defaultValue: "Inward depth", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var triggerLength: LocalizedStringResource {
            LocalizedStringResource("settings.triggerLength", defaultValue: "Length along edge", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var incompleteAction: LocalizedStringResource {
            LocalizedStringResource("settings.incompleteAction", defaultValue: "Not configured · this action will not run until its fields are complete.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var newRaycast: LocalizedStringResource {
            LocalizedStringResource("settings.newRaycast", defaultValue: "Raycast Command", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var configureDial: LocalizedStringResource {
            LocalizedStringResource("settings.configureDial", defaultValue: "Configure Command Dial", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var edgeHelp: LocalizedStringResource {
            LocalizedStringResource("settings.edgeHelp", defaultValue: "Edge gestures start at the trackpad border. Enabled start areas cannot overlap.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var customWindowLayout: LocalizedStringResource {
            LocalizedStringResource("settings.customWindowLayout", defaultValue: "Custom window layout", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var customizeWindowLayout: LocalizedStringResource {
            LocalizedStringResource("settings.customizeWindowLayout", defaultValue: "Customize proportions…", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var windowWidth: LocalizedStringResource {
            LocalizedStringResource("settings.windowWidth", defaultValue: "Width", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var windowHeight: LocalizedStringResource {
            LocalizedStringResource("settings.windowHeight", defaultValue: "Height", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var windowHorizontalAlignment: LocalizedStringResource {
            LocalizedStringResource("settings.windowHorizontalAlignment", defaultValue: "Horizontal alignment", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var windowVerticalAlignment: LocalizedStringResource {
            LocalizedStringResource("settings.windowVerticalAlignment", defaultValue: "Vertical alignment", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var windowAlignLeft: LocalizedStringResource {
            LocalizedStringResource("settings.windowAlignLeft", defaultValue: "Left", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var windowAlignRight: LocalizedStringResource {
            LocalizedStringResource("settings.windowAlignRight", defaultValue: "Right", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var windowAlignCenter: LocalizedStringResource {
            LocalizedStringResource("settings.windowAlignCenter", defaultValue: "Center", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var windowAlignTop: LocalizedStringResource {
            LocalizedStringResource("settings.windowAlignTop", defaultValue: "Top", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var windowAlignBottom: LocalizedStringResource {
            LocalizedStringResource("settings.windowAlignBottom", defaultValue: "Bottom", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var windowMargin: LocalizedStringResource {
            LocalizedStringResource("settings.windowMargin", defaultValue: "Outer margin (pt)", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var customWindowLayoutHelp: LocalizedStringResource {
            LocalizedStringResource("settings.customWindowLayoutHelp", defaultValue: "Applies to the focused window on its current display. Proportions use the work area after outer margins, Dock, menu bar and visible Stage Manager strip are reserved.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var editAction: LocalizedStringResource {
            LocalizedStringResource("settings.editAction", defaultValue: "Edit Action", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var name: LocalizedStringResource {
            LocalizedStringResource("settings.name", defaultValue: "Name", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shortcut: LocalizedStringResource {
            LocalizedStringResource("settings.shortcut", defaultValue: "Shortcut", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var noApplication: LocalizedStringResource {
            LocalizedStringResource("settings.noApplication", defaultValue: "No application selected", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var url: LocalizedStringResource {
            LocalizedStringResource("settings.url", defaultValue: "URL", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var command: LocalizedStringResource {
            LocalizedStringResource("settings.command", defaultValue: "Command", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var workingDirectory: LocalizedStringResource {
            LocalizedStringResource("settings.workingDirectory", defaultValue: "Working Directory (optional)", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastDeeplink: LocalizedStringResource {
            LocalizedStringResource("settings.raycastDeeplink", defaultValue: "Raycast Deeplink", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastNeedsSetup: LocalizedStringResource {
            LocalizedStringResource("settings.raycastNeedsSetup", defaultValue: "Connect this template action to a Raycast command on this Mac.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastValid: LocalizedStringResource {
            LocalizedStringResource("settings.raycastValid", defaultValue: "Valid Raycast command link", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastInvalid: LocalizedStringResource {
            LocalizedStringResource("settings.raycastInvalid", defaultValue: "Enter a valid raycast://extensions/owner/extension/command link. Check the path and launch options.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastUseSuggestedName: LocalizedStringResource {
            LocalizedStringResource("settings.raycastUseSuggestedName", defaultValue: "Use suggested name", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastInstall: LocalizedStringResource {
            LocalizedStringResource("settings.raycastInstall", defaultValue: "Install Raycast…", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastCheckStatus: LocalizedStringResource {
            LocalizedStringResource("settings.raycastCheckStatus", defaultValue: "Check again", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastTestLaunch: LocalizedStringResource {
            LocalizedStringResource("settings.raycastTestLaunch", defaultValue: "Test Launch", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastTestHelp: LocalizedStringResource {
            LocalizedStringResource("settings.raycastTestHelp", defaultValue: "Testing launches the command once. Raycast may ask for setup or permissions. A sent request does not confirm completion.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastAdvanced: LocalizedStringResource {
            LocalizedStringResource("settings.raycastAdvanced", defaultValue: "Advanced launch options", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastLaunchType: LocalizedStringResource {
            LocalizedStringResource("settings.raycastLaunchType", defaultValue: "Launch type", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastDefaultLaunch: LocalizedStringResource {
            LocalizedStringResource("settings.raycastDefaultLaunch", defaultValue: "Raycast default", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastUserInitiated: LocalizedStringResource {
            LocalizedStringResource("settings.raycastUserInitiated", defaultValue: "User initiated", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastBackground: LocalizedStringResource {
            LocalizedStringResource("settings.raycastBackground", defaultValue: "Background", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastArguments: LocalizedStringResource {
            LocalizedStringResource("settings.raycastArguments", defaultValue: "Arguments (JSON object)", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastContext: LocalizedStringResource {
            LocalizedStringResource("settings.raycastContext", defaultValue: "Context (JSON object)", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastIncludeFallback: LocalizedStringResource {
            LocalizedStringResource("settings.raycastIncludeFallback", defaultValue: "Include fallback text", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastFallback: LocalizedStringResource {
            LocalizedStringResource("settings.raycastFallback", defaultValue: "Fallback text", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastOptionsHelp: LocalizedStringResource {
            LocalizedStringResource("settings.raycastOptionsHelp", defaultValue: "Arguments and context must be JSON objects. Empty fields omit these options. Other query parameters are preserved.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastApplyOptions: LocalizedStringResource {
            LocalizedStringResource("settings.raycastApplyOptions", defaultValue: "Apply launch options", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastOptionsInvalid: LocalizedStringResource {
            LocalizedStringResource("settings.raycastOptionsInvalid", defaultValue: "Options were not applied. Use userInitiated or background and valid JSON objects for arguments and context. The saved link is unchanged.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastUnavailable: LocalizedStringResource {
            LocalizedStringResource("settings.raycastUnavailable", defaultValue: "Raycast connection unavailable in this session", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastInstalled: LocalizedStringResource {
            LocalizedStringResource("settings.raycastInstalled", defaultValue: "Raycast is installed", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastMissing: LocalizedStringResource {
            LocalizedStringResource("settings.raycastMissing", defaultValue: "Raycast is not installed on this Mac", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastRequested: LocalizedStringResource {
            LocalizedStringResource("settings.raycastRequested", defaultValue: "Launch request sent; completion is not confirmed.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastFailed: LocalizedStringResource {
            LocalizedStringResource("settings.raycastFailed", defaultValue: "The launch request could not be sent.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastSuppressed: LocalizedStringResource {
            LocalizedStringResource("settings.raycastSuppressed", defaultValue: "Launch paused by the current session.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var connectCommand: LocalizedStringResource {
            LocalizedStringResource("settings.connectCommand", defaultValue: "Connect command…", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var requiredCommandsMissing: LocalizedStringResource {
            LocalizedStringResource("settings.requiredCommandsMissing", defaultValue: "Connect and enable the required commands before this gesture can run.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastHelp: LocalizedStringResource {
            LocalizedStringResource("settings.raycastHelp", defaultValue: "In Raycast, choose Copy Deeplink for the command, then paste it here.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var continuousActionHelp: LocalizedStringResource {
            LocalizedStringResource("settings.continuousActionHelp", defaultValue: "This action updates continuously while its gesture moves.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var newAction: LocalizedStringResource {
            LocalizedStringResource("settings.newAction", defaultValue: "New Action", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shortcutRecording: LocalizedStringResource {
            LocalizedStringResource("settings.shortcutRecording", defaultValue: "Press a shortcut · Esc to cancel", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shortcutClear: LocalizedStringResource {
            LocalizedStringResource("settings.shortcutClear", defaultValue: "Clear", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shortcutInvalid: LocalizedStringResource {
            LocalizedStringResource("settings.shortcutInvalid", defaultValue: "Press a key or key combination. Modifier keys alone cannot be recorded.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shortcutTarget: LocalizedStringResource {
            LocalizedStringResource("settings.shortcutTarget", defaultValue: "Test target", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shortcutForeground: LocalizedStringResource {
            LocalizedStringResource("settings.shortcutForeground", defaultValue: "The app in use when the gesture starts", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shortcutNoTarget: LocalizedStringResource {
            LocalizedStringResource("settings.shortcutNoTarget", defaultValue: "Open Settings from the app you want to test.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shortcutTest: LocalizedStringResource {
            LocalizedStringResource("settings.shortcutTest", defaultValue: "Test shortcut", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shortcutTesting: LocalizedStringResource {
            LocalizedStringResource("settings.shortcutTesting", defaultValue: "Testing…", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shortcutSent: LocalizedStringResource {
            LocalizedStringResource("settings.shortcutSent", defaultValue: "Shortcut sent. Check the result in the target app.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shortcutTestFailed: LocalizedStringResource {
            LocalizedStringResource("settings.shortcutTestFailed", defaultValue: "Unable to send the shortcut. Check Accessibility permission and reopen Settings from the target app.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shortcutTestSuppressed: LocalizedStringResource {
            LocalizedStringResource("settings.shortcutTestSuppressed", defaultValue: "Testing is paused while Debug mode is enabled.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shortcutTestHelp: LocalizedStringResource {
            LocalizedStringResource("settings.shortcutTestHelp", defaultValue: "Testing brings this app to the front and sends the shortcut once. Apps may use different shortcuts; edit the action to match yours.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var recordShortcut: LocalizedStringResource {
            LocalizedStringResource("settings.recordShortcut", defaultValue: "Click, then press a shortcut", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var gesture: LocalizedStringResource {
            LocalizedStringResource("settings.gesture", defaultValue: "Gesture", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var enableGesture: LocalizedStringResource {
            LocalizedStringResource("settings.enableGesture", defaultValue: "Enable this gesture", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var mode: LocalizedStringResource {
            LocalizedStringResource("settings.mode", defaultValue: "Mode", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var zones: LocalizedStringResource {
            LocalizedStringResource("settings.zones", defaultValue: "Zones", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var continuous: LocalizedStringResource {
            LocalizedStringResource("settings.continuous", defaultValue: "Continuous", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var control: LocalizedStringResource {
            LocalizedStringResource("settings.control", defaultValue: "Control", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var notConfigured: LocalizedStringResource {
            LocalizedStringResource("settings.notConfigured", defaultValue: "Not configured", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var neutralDistance: LocalizedStringResource {
            LocalizedStringResource("settings.neutralDistance", defaultValue: "Safe zone", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var armingSeconds: LocalizedStringResource {
            LocalizedStringResource("settings.armingSeconds", defaultValue: "Hold before activation (s)", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var haptics: LocalizedStringResource {
            LocalizedStringResource("settings.haptics", defaultValue: "Haptic feedback", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var freezePointer: LocalizedStringResource {
            LocalizedStringResource("settings.freezePointer", defaultValue: "Keep pointer still", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var rejectedChange: LocalizedStringResource {
            LocalizedStringResource("settings.rejectedChange", defaultValue: "This change could not be applied. Correct the fields or try editing again.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var zonesPerDirection: LocalizedStringResource {
            LocalizedStringResource("settings.zonesPerDirection", defaultValue: "Zones per direction", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var assignHelp: LocalizedStringResource {
            LocalizedStringResource("settings.assignHelp", defaultValue: "Add an action in the Actions tab, then assign it here.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var leftDirection: LocalizedStringResource {
            LocalizedStringResource("settings.leftDirection", defaultValue: "← Left", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var rightDirection: LocalizedStringResource {
            LocalizedStringResource("settings.rightDirection", defaultValue: "Right →", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var downDirection: LocalizedStringResource {
            LocalizedStringResource("settings.downDirection", defaultValue: "↓ Down", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var upDirection: LocalizedStringResource {
            LocalizedStringResource("settings.upDirection", defaultValue: "Up ↑", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var settings: LocalizedStringResource {
            LocalizedStringResource("settings.settings", defaultValue: "Settings", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var showInMenuBar: LocalizedStringResource {
            LocalizedStringResource("settings.showInMenuBar", defaultValue: "Show icon in menu bar", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var showInDock: LocalizedStringResource {
            LocalizedStringResource("settings.showInDock", defaultValue: "Show icon in Dock", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var applicationBehavior: LocalizedStringResource {
            LocalizedStringResource("settings.applicationBehavior", defaultValue: "App behavior", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var launchAtLogin: LocalizedStringResource {
            LocalizedStringResource("settings.launchAtLogin", defaultValue: "Launch at login", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var loginItemChangeFailed: LocalizedStringResource {
            LocalizedStringResource("settings.loginItemChangeFailed", defaultValue: "Couldn’t change the login item.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var loginItemNeedsApproval: LocalizedStringResource {
            LocalizedStringResource("settings.loginItemNeedsApproval", defaultValue: "Allow Spira in Login Items to finish setup.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var loginItemUnavailable: LocalizedStringResource {
            LocalizedStringResource("settings.loginItemUnavailable", defaultValue: "Launch at login is unavailable.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var openLoginItems: LocalizedStringResource {
            LocalizedStringResource("settings.openLoginItems", defaultValue: "Open Login Items", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var permissions: LocalizedStringResource {
            LocalizedStringResource("settings.permissions", defaultValue: "Permissions", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var dialActions: LocalizedStringResource {
            LocalizedStringResource("settings.dialActions", defaultValue: "Actions", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var dialSharedPreferences: LocalizedStringResource {
            LocalizedStringResource("settings.dialSharedPreferences", defaultValue: "Shared Dial preferences", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var dialOperationAppearance: LocalizedStringResource {
            LocalizedStringResource("settings.dialOperationAppearance", defaultValue: "Operation and appearance", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var stageSelectionBoundaries: LocalizedStringResource {
            LocalizedStringResource("settings.stageSelectionBoundaries", defaultValue: "Selection boundaries", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var dialHandedness: LocalizedStringResource {
            LocalizedStringResource("settings.dialHandedness", defaultValue: "Dial hand configuration", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var dialHandednessHelp: LocalizedStringResource {
            LocalizedStringResource("settings.dialHandednessHelp", defaultValue: "Mirror the Dial and rotation direction for your preferred hand. Action order stays the same. Applies on the next contact.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var dialRightHand: LocalizedStringResource {
            LocalizedStringResource("settings.dialRightHand", defaultValue: "Right hand", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var dialLeftHand: LocalizedStringResource {
            LocalizedStringResource("settings.dialLeftHand", defaultValue: "Left hand", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var dialClockwiseHelp: LocalizedStringResource {
            LocalizedStringResource("settings.dialClockwiseHelp", defaultValue: "Rotate clockwise to choose actions; rotate back to cancel. This preview does not execute actions.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var dialCounterclockwiseHelp: LocalizedStringResource {
            LocalizedStringResource("settings.dialCounterclockwiseHelp", defaultValue: "Rotate counterclockwise to choose actions; rotate back to cancel. This preview does not execute actions.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var dialPreferencesHelp: LocalizedStringResource {
            LocalizedStringResource("settings.dialPreferencesHelp", defaultValue: "Dial behavior and appearance apply to all apps.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var gestureBehavior: LocalizedStringResource {
            LocalizedStringResource("settings.gestureBehavior", defaultValue: "Gesture behavior", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var appearance: LocalizedStringResource {
            LocalizedStringResource("settings.appearance", defaultValue: "Appearance", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var replaceDial: LocalizedStringResource {
            LocalizedStringResource("settings.replaceDial", defaultValue: "Replace Dial", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var reviewDialChanges: LocalizedStringResource {
            LocalizedStringResource("settings.reviewDialChanges", defaultValue: "Review Changes", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var allApps: LocalizedStringResource {
            LocalizedStringResource("settings.allApps", defaultValue: "Global", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var dial: LocalizedStringResource {
            LocalizedStringResource("settings.dial", defaultValue: "Command Dial", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var noGesture: LocalizedStringResource {
            LocalizedStringResource("settings.noGesture", defaultValue: "No Gesture Selected", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var selectGestureHelp: LocalizedStringResource {
            LocalizedStringResource("settings.selectGestureHelp", defaultValue: "Select a start area or add a gesture.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var navigation: LocalizedStringResource {
            LocalizedStringResource("settings.navigation", defaultValue: "Main navigation", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var browseApplications: LocalizedStringResource {
            LocalizedStringResource("settings.browseApplications", defaultValue: "Choose application", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var searchApplications: LocalizedStringResource {
            LocalizedStringResource("settings.searchApplications", defaultValue: "Search applications", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var applicationActions: LocalizedStringResource {
            LocalizedStringResource("settings.applicationActions", defaultValue: "Application actions", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var applications: LocalizedStringResource {
            LocalizedStringResource("settings.applications", defaultValue: "APPLICATIONS", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var defaultSettings: LocalizedStringResource {
            LocalizedStringResource("settings.defaultSettings", defaultValue: "Default settings", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var appSettings: LocalizedStringResource {
            LocalizedStringResource("settings.appSettings", defaultValue: "App settings", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var addApplication: LocalizedStringResource {
            LocalizedStringResource("settings.addApplication", defaultValue: "Add Application…", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var removeApplication: LocalizedStringResource {
            LocalizedStringResource("settings.removeApplication", defaultValue: "Remove Application", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var inputMonitoring: LocalizedStringResource {
            LocalizedStringResource("settings.inputMonitoring", defaultValue: "Input Monitoring", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var accessibility: LocalizedStringResource {
            LocalizedStringResource("settings.accessibility", defaultValue: "Accessibility", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var rotationSensitivity: LocalizedStringResource {
            LocalizedStringResource("settings.rotationSensitivity", defaultValue: "Rotation sensitivity", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var faster: LocalizedStringResource {
            LocalizedStringResource("settings.faster", defaultValue: "Faster · 45°", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var precise: LocalizedStringResource {
            LocalizedStringResource("settings.precise", defaultValue: "More precise · 180°", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var freezeGestures: LocalizedStringResource {
            LocalizedStringResource("settings.freezeGestures", defaultValue: "Keep pointer still during gestures", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var bubbleSpacing: LocalizedStringResource {
            LocalizedStringResource("settings.bubbleSpacing", defaultValue: "Bubble spacing", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var spacingHelp: LocalizedStringResource {
            LocalizedStringResource("settings.spacingHelp", defaultValue: "Compact · Balanced · Roomy. Applies to the next ring.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var backgroundBlur: LocalizedStringResource {
            LocalizedStringResource("settings.backgroundBlur", defaultValue: "Background blur", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var stronger: LocalizedStringResource {
            LocalizedStringResource("settings.stronger", defaultValue: "Stronger", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var blurHelp: LocalizedStringResource {
            LocalizedStringResource("settings.blurHelp", defaultValue: "Blurs the App behind the ring without adding a gray material tint. Applies to the next ring.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var granted: LocalizedStringResource {
            LocalizedStringResource("settings.granted", defaultValue: "Granted", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var needed: LocalizedStringResource {
            LocalizedStringResource("settings.needed", defaultValue: "Needed", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var openSettings: LocalizedStringResource {
            LocalizedStringResource("settings.openSettings", defaultValue: "Open Settings", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var valueRecommendations: LocalizedStringResource {
            LocalizedStringResource("settings.valueRecommendations", defaultValue: "Recommendations", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var allowedValueRange: LocalizedStringResource {
            LocalizedStringResource("settings.allowedValueRange", defaultValue: "Allowed range", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var simulatedTravel: LocalizedStringResource {
            LocalizedStringResource("settings.simulatedTravel", defaultValue: "Slide distance", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var preferenceEditable: LocalizedStringResource {
            LocalizedStringResource("settings.preferenceEditable", defaultValue: "This setting can be changed.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var preferenceConstrained: LocalizedStringResource {
            LocalizedStringResource("settings.preferenceConstrained", defaultValue: "This template limits the available choices.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var preferenceNotApplicable: LocalizedStringResource {
            LocalizedStringResource("settings.preferenceNotApplicable", defaultValue: "This setting does not apply to the current mode.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var valueRange: LocalizedStringResource {
            LocalizedStringResource("settings.valueRange", defaultValue: "Value range", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var valueMinimum: LocalizedStringResource {
            LocalizedStringResource("settings.valueMinimum", defaultValue: "Minimum", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var valueMaximum: LocalizedStringResource {
            LocalizedStringResource("settings.valueMaximum", defaultValue: "Maximum", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var valueMappingLocked: LocalizedStringResource {
            LocalizedStringResource("settings.valueMappingLocked", defaultValue: "This template limits which settings you can change.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var valueMappingRejected: LocalizedStringResource {
            LocalizedStringResource("settings.valueMappingRejected", defaultValue: "Use valid values allowed by this template.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var valueMappingReset: LocalizedStringResource {
            LocalizedStringResource("settings.valueMappingReset", defaultValue: "Use template defaults", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var custom: LocalizedStringResource {
            LocalizedStringResource("settings.custom", defaultValue: "Custom", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var addAction: LocalizedStringResource {
            LocalizedStringResource("settings.addAction", defaultValue: "Add Action", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var unnamedAction: LocalizedStringResource {
            LocalizedStringResource("settings.unnamedAction", defaultValue: "Unnamed Action", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var removeFromMenu: LocalizedStringResource {
            LocalizedStringResource("settings.removeFromMenu", defaultValue: "Remove from this menu", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var noDialActions: LocalizedStringResource {
            LocalizedStringResource("settings.noDialActions", defaultValue: "No actions assigned. This menu stays off until you add one.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var createAction: LocalizedStringResource {
            LocalizedStringResource("settings.createAction", defaultValue: "Create Action…", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var feedback: LocalizedStringResource {
            LocalizedStringResource("settings.feedback", defaultValue: "Feedback", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var dismiss: LocalizedStringResource {
            LocalizedStringResource("settings.dismiss", defaultValue: "Dismiss", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var configuration: LocalizedStringResource {
            LocalizedStringResource("settings.configuration", defaultValue: "Configuration", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var rotationSensitivityHelp: LocalizedStringResource {
            LocalizedStringResource("settings.rotationSensitivityHelp", defaultValue: "Higher sensitivity moves farther with the same rotation. Movement stays consistent with any number of bubbles. Rotate to choose; lift to finish.", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func rotationSensitivitySummary(_ percent: Int) -> LocalizedStringResource {
            LocalizedStringResource("settings.rotationSensitivitySummary", defaultValue: "\(percent)%", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func blurPoints(_ points: Int) -> LocalizedStringResource {
            LocalizedStringResource("settings.blurPoints", defaultValue: "\(points) pt", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func zoneNumber(_ number: Int) -> LocalizedStringResource {
            LocalizedStringResource("settings.zoneNumber", defaultValue: "Zone \(number)", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func tapRegionCount(_ count: Int) -> LocalizedStringResource {
            LocalizedStringResource("settings.tapRegionCount", defaultValue: "\(count) regions", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func zoneCount(_ count: Int) -> LocalizedStringResource {
            LocalizedStringResource("settings.zoneCount", defaultValue: "\(count) zones", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func disabledName(_ name: String) -> LocalizedStringResource {
            LocalizedStringResource("settings.disabledName", defaultValue: "\(name) (disabled)", table: "Settings", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
    }
    enum System {
        static var shuttleCommandFailed: LocalizedStringResource {
            LocalizedStringResource("system.shuttleCommandFailed", defaultValue: "The shuttle command could not be sent. This gesture has ended.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shuttleStopUnconfirmed: LocalizedStringResource {
            LocalizedStringResource("system.shuttleStopUnconfirmed", defaultValue: "The stop command could not be sent. Check playback in the target app.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shuttleRequestedStop: LocalizedStringResource {
            LocalizedStringResource("system.shuttleRequestedStop", defaultValue: "Requested: stop", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shuttleRequestedReverse1: LocalizedStringResource {
            LocalizedStringResource("system.shuttleRequestedReverse1", defaultValue: "Requested: reverse 1×", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shuttleRequestedReverse2: LocalizedStringResource {
            LocalizedStringResource("system.shuttleRequestedReverse2", defaultValue: "Requested: reverse 2×", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shuttleRequestedReverse4: LocalizedStringResource {
            LocalizedStringResource("system.shuttleRequestedReverse4", defaultValue: "Requested: reverse 4×", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shuttleRequestedForward1: LocalizedStringResource {
            LocalizedStringResource("system.shuttleRequestedForward1", defaultValue: "Requested: forward 1×", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shuttleRequestedForward2: LocalizedStringResource {
            LocalizedStringResource("system.shuttleRequestedForward2", defaultValue: "Requested: forward 2×", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shuttleRequestedForward4: LocalizedStringResource {
            LocalizedStringResource("system.shuttleRequestedForward4", defaultValue: "Requested: forward 4×", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var macOSShortcutCatalogExitFailed: LocalizedStringResource {
            LocalizedStringResource("system.macOSShortcutCatalogExitFailed", defaultValue: "Shortcuts could not list your library. Review the reported error and refresh.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var macOSShortcutCatalogTruncated: LocalizedStringResource {
            LocalizedStringResource("system.macOSShortcutCatalogTruncated", defaultValue: "The shortcut list is too large. No incomplete list was loaded.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var macOSShortcutMissing: LocalizedStringResource {
            LocalizedStringResource("system.macOSShortcutMissing", defaultValue: "This shortcut is unavailable. Refresh and choose another shortcut.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var macOSShortcutAmbiguous: LocalizedStringResource {
            LocalizedStringResource("system.macOSShortcutAmbiguous", defaultValue: "Several shortcuts have the same name. Rename them in Shortcuts, then refresh.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var processFailed: LocalizedStringResource {
            LocalizedStringResource("system.processFailed", defaultValue: "The command failed.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var processTimedOut: LocalizedStringResource {
            LocalizedStringResource("system.processTimedOut", defaultValue: "The command timed out. Its local process was stopped; completed effects are not undone.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var processBusy: LocalizedStringResource {
            LocalizedStringResource("system.processBusy", defaultValue: "Too many commands are running. Try again after one finishes.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var applicationLaunchFailed: LocalizedStringResource {
            LocalizedStringResource("system.applicationLaunchFailed", defaultValue: "Could not open or activate the application. Choose another app or try again.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var brightnessBuiltInDisplay: LocalizedStringResource {
            LocalizedStringResource("system.brightnessBuiltInDisplay", defaultValue: "Built-in display", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var brightnessExternalDisplay: LocalizedStringResource {
            LocalizedStringResource("system.brightnessExternalDisplay", defaultValue: "External display", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var brightnessUnsupported: LocalizedStringResource {
            LocalizedStringResource("system.brightnessUnsupported", defaultValue: "Brightness control is unavailable on this display.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var brightnessReadUnavailable: LocalizedStringResource {
            LocalizedStringResource("system.brightnessReadUnavailable", defaultValue: "Cannot read brightness from the captured display. It may not support brightness control.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var brightnessWriteFailed: LocalizedStringResource {
            LocalizedStringResource("system.brightnessWriteFailed", defaultValue: "The display did not accept the brightness change. Adjustment stopped.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var duplicateApplicationProfile: LocalizedStringResource {
            LocalizedStringResource("system.duplicateApplicationProfile", defaultValue: "An App can have only one Profile. Remove the duplicate App Profile.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var invalidProfileApplication: LocalizedStringResource {
            LocalizedStringResource("system.invalidProfileApplication", defaultValue: "The global Profile has no App identifier. Each App Profile requires a valid bundle identifier.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var gesturePermissionsRequired: LocalizedStringResource {
            LocalizedStringResource("system.gesturePermissionsRequired", defaultValue: "Gestures need Input Monitoring and Accessibility access.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var gestureTrackpadUnavailable: LocalizedStringResource {
            LocalizedStringResource("system.gestureTrackpadUnavailable", defaultValue: "No available trackpad. Gestures cannot run.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var gestureInputUnavailable: LocalizedStringResource {
            LocalizedStringResource("system.gestureInputUnavailable", defaultValue: "Touch input needs attention. Gestures cannot run.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var menuPreparing: LocalizedStringResource {
            LocalizedStringResource("system.menuPreparing", defaultValue: "Spira · Starting", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var menuPermissions: LocalizedStringResource {
            LocalizedStringResource("system.menuPermissions", defaultValue: "Spira · Permissions required", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var menuSetup: LocalizedStringResource {
            LocalizedStringResource("system.menuSetup", defaultValue: "Spira · Setup in progress", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var menuDisconnected: LocalizedStringResource {
            LocalizedStringResource("system.menuDisconnected", defaultValue: "Spira · Trackpad unavailable", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var menuInputUnavailable: LocalizedStringResource {
            LocalizedStringResource("system.menuInputUnavailable", defaultValue: "Spira · Input needs attention", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var menuDebug: LocalizedStringResource {
            LocalizedStringResource("system.menuDebug", defaultValue: "Spira · Debug mode", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var menuRunning: LocalizedStringResource {
            LocalizedStringResource("system.menuRunning", defaultValue: "Spira · Running", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var aboutSpira: LocalizedStringResource {
            LocalizedStringResource("system.aboutSpira", defaultValue: "About Spira", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var windowFullScreenPreview: LocalizedStringResource {
            LocalizedStringResource("system.windowFullScreenPreview", defaultValue: "Full-screen Space", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var windowExitFullScreenPreview: LocalizedStringResource {
            LocalizedStringResource("system.windowExitFullScreenPreview", defaultValue: "Return to desktop window", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var windowUnavailable: LocalizedStringResource {
            LocalizedStringResource("system.windowUnavailable", defaultValue: "The focused window is unavailable. Check Accessibility access for Spira.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var windowUnsupported: LocalizedStringResource {
            LocalizedStringResource("system.windowUnsupported", defaultValue: "This window does not support this command.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var windowRestorePreview: LocalizedStringResource {
            LocalizedStringResource("system.windowRestorePreview", defaultValue: "Original position and size", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var windowNoHistory: LocalizedStringResource {
            LocalizedStringResource("system.windowNoHistory", defaultValue: "No original window position and size are available to restore.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var windowConstrained: LocalizedStringResource {
            LocalizedStringResource("system.windowConstrained", defaultValue: "The app limited the window size. Placement is incomplete.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var windowFailed: LocalizedStringResource {
            LocalizedStringResource("system.windowFailed", defaultValue: "Could not verify window placement. Try again with a responsive window.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var checkForUpdates: LocalizedStringResource {
            LocalizedStringResource("system.checkForUpdates", defaultValue: "Check for Updates…", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }


        static var gestureReadySlide: LocalizedStringResource {
            LocalizedStringResource("system.gestureReadySlide", defaultValue: "Ready · Slide to control", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }


        static var gestureRelease: LocalizedStringResource {
            LocalizedStringResource("system.gestureRelease", defaultValue: "Ready · Release to run", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var openSpira: LocalizedStringResource {
            LocalizedStringResource("system.openSpira", defaultValue: "Open Spira", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static func sharedActionInUse(_ usages: String) -> LocalizedStringResource {
            LocalizedStringResource("system.sharedActionInUse", defaultValue: "This shared action is still assigned: \(usages)", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static func gestureUsage(_ profile: String, _ gesture: String) -> LocalizedStringResource {
            LocalizedStringResource("system.gestureUsage", defaultValue: "\(profile) · \(gesture)", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static func dialUsage(_ profile: String) -> LocalizedStringResource {
            LocalizedStringResource("system.dialUsage", defaultValue: "\(profile) · Command Dial", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var settingsPreview: LocalizedStringResource {
            LocalizedStringResource("system.settingsPreview", defaultValue: "Spira · UI Preview", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var settingsWindow: LocalizedStringResource {
            LocalizedStringResource("system.settingsWindow", defaultValue: "Spira Settings", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var chooseApplication: LocalizedStringResource {
            LocalizedStringResource("system.chooseApplication", defaultValue: "Choose an application for this profile", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var defaultProfileRequired: LocalizedStringResource {
            LocalizedStringResource("system.defaultProfileRequired", defaultValue: "Exactly one Default profile is required.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var dialRequired: LocalizedStringResource {
            LocalizedStringResource("system.dialRequired", defaultValue: "All Apps needs an explicit Dial configuration.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var duplicateAction: LocalizedStringResource {
            LocalizedStringResource("system.duplicateAction", defaultValue: "Duplicate or empty shared action ID.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var duplicateProfile: LocalizedStringResource {
            LocalizedStringResource("system.duplicateProfile", defaultValue: "Duplicate profile ID.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var centerHold: LocalizedStringResource {
            LocalizedStringResource("system.centerHold", defaultValue: "A center single-finger gesture needs an arming hold.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var invalidFile: LocalizedStringResource {
            LocalizedStringResource("system.invalidFile", defaultValue: "The file does not contain valid Spira configuration.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var fileTooLarge: LocalizedStringResource {
            LocalizedStringResource("system.fileTooLarge", defaultValue: "The file exceeds the 2 MB limit.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var actionDisabled: LocalizedStringResource {
            LocalizedStringResource("system.actionDisabled", defaultValue: "Action is disabled.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var targetChanged: LocalizedStringResource {
            LocalizedStringResource("system.targetChanged", defaultValue: "The target application changed before the shortcut ran.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var keyboardFailed: LocalizedStringResource {
            LocalizedStringResource("system.keyboardFailed", defaultValue: "Could not create keyboard events.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var appNotInstalled: LocalizedStringResource {
            LocalizedStringResource("system.appNotInstalled", defaultValue: "Application is not installed.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var urlFailed: LocalizedStringResource {
            LocalizedStringResource("system.urlFailed", defaultValue: "Could not open URL.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var brightnessUnavailable: LocalizedStringResource {
            LocalizedStringResource("system.brightnessUnavailable", defaultValue: "Brightness control is unavailable for the main display.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var scalarControlUnavailable: LocalizedStringResource {
            LocalizedStringResource("system.scalarControlUnavailable", defaultValue: "This control is unavailable.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var scalarRestoreFailed: LocalizedStringResource {
            LocalizedStringResource("system.scalarRestoreFailed", defaultValue: "The initial value could not be restored.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var scalarReadUnavailable: LocalizedStringResource {
            LocalizedStringResource("system.scalarReadUnavailable", defaultValue: "Adjustment stopped because the current value could not be read.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var scalarControlFailed: LocalizedStringResource {
            LocalizedStringResource("system.scalarControlFailed", defaultValue: "Adjustment stopped because the control failed.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var scalarControlChanged: LocalizedStringResource {
            LocalizedStringResource("system.scalarControlChanged", defaultValue: "Adjustment stopped because the value changed elsewhere.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var continuousSessionRequired: LocalizedStringResource {
            LocalizedStringResource("system.continuousSessionRequired", defaultValue: "Continuous controls need a gesture session.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var localSetupRequired: LocalizedStringResource {
            LocalizedStringResource("system.localSetupRequired", defaultValue: "This action needs local configuration.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastNotInstalled: LocalizedStringResource {
            LocalizedStringResource("system.raycastNotInstalled", defaultValue: "Raycast is not installed.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var invalidRaycast: LocalizedStringResource {
            LocalizedStringResource("system.invalidRaycast", defaultValue: "Invalid Raycast deeplink.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastFailed: LocalizedStringResource {
            LocalizedStringResource("system.raycastFailed", defaultValue: "Raycast did not open the command.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var cancelAccessibility: LocalizedStringResource {
            LocalizedStringResource("system.cancelAccessibility", defaultValue: "Spira: cancel", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var debug: LocalizedStringResource {
            LocalizedStringResource("system.debug", defaultValue: "DEBUG", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var profileIDRequired: LocalizedStringResource {
            LocalizedStringResource("system.profileIDRequired", defaultValue: "A profile needs an ID.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var actionIDRequired: LocalizedStringResource {
            LocalizedStringResource("system.actionIDRequired", defaultValue: "An action needs an ID.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var dialFiveLimit: LocalizedStringResource {
            LocalizedStringResource("system.dialFiveLimit", defaultValue: "The Command Dial can hold five actions.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func unsupportedVersion(_ version: Int) -> LocalizedStringResource {
            LocalizedStringResource("system.unsupportedVersion", defaultValue: "Unsupported Spira schema version \(version).", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func saveFailed(_ reason: String) -> LocalizedStringResource {
            LocalizedStringResource("system.saveFailed", defaultValue: "Could not save settings: \(reason)", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var configurationRecoveryRequired: LocalizedStringResource {
            LocalizedStringResource("system.configurationRecoveryRequired", defaultValue: "Preserve your original settings, then restore a current backup or rebuild to resume gestures.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var configurationRetry: LocalizedStringResource {
            LocalizedStringResource("system.configurationRetry", defaultValue: "Read Again", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var configurationRestore: LocalizedStringResource {
            LocalizedStringResource("system.configurationRestore", defaultValue: "Restore Backup…", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var configurationRebuild: LocalizedStringResource {
            LocalizedStringResource("system.configurationRebuild", defaultValue: "Back Up and Rebuild…", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var configurationRestoreHelp: LocalizedStringResource {
            LocalizedStringResource("system.configurationRestoreHelp", defaultValue: "Choose a full settings export or local backup in the current format. Older backups require a compatible older App.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var configurationRecoveryReview: LocalizedStringResource {
            LocalizedStringResource("system.configurationRecoveryReview", defaultValue: "Replace Saved Settings?", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func configurationRecoveryConfirm(_ profiles: String) -> LocalizedStringResource {
            LocalizedStringResource("system.configurationRecoveryConfirm", defaultValue: "This replaces all saved gesture settings with these profiles: \(profiles). The original file is backed up first. If backup fails, nothing is replaced.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var configurationRecoveryApply: LocalizedStringResource {
            LocalizedStringResource("system.configurationRecoveryApply", defaultValue: "Replace Settings", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var authorImportBusy: LocalizedStringResource {
            LocalizedStringResource("system.authorImportBusy", defaultValue: "Finish or cancel the current edit or review, then retry importing the package.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var importAuthorPackage: LocalizedStringResource {
            LocalizedStringResource("system.importAuthorPackage", defaultValue: "Import Package…", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var externalAuthorPackage: LocalizedStringResource {
            LocalizedStringResource("system.externalAuthorPackage", defaultValue: "Imported Configuration", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func authorPackageRequirements(_ version: String) -> LocalizedStringResource {
            LocalizedStringResource("system.authorPackageRequirements", defaultValue: "Requires Spira \(version) or later. Review actions and local setup before applying.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var configurationChangedOnDisk: LocalizedStringResource {
            LocalizedStringResource("system.configurationChangedOnDisk", defaultValue: "Saved settings changed outside Spira. Read them again before editing.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func loadFailed(_ reason: String) -> LocalizedStringResource {
            LocalizedStringResource("system.loadFailed", defaultValue: "Saved configuration could not be loaded: \(reason)", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func gestureOverlap(_ first: String, _ second: String, _ profile: String) -> LocalizedStringResource {
            LocalizedStringResource("system.gestureOverlap", defaultValue: "Gesture \(first) overlaps \(second) in \(profile).", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func invalidDial(_ name: String) -> LocalizedStringResource {
            LocalizedStringResource("system.invalidDial", defaultValue: "Invalid Dial action list in \(name).", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func invalidEdgeSlots(_ name: String) -> LocalizedStringResource {
            LocalizedStringResource("system.invalidEdgeSlots", defaultValue: "Invalid trackpad configuration in \(name). Each edge has one fixed setting; All Apps requires all four edges.", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func duplicateGesture(_ name: String) -> LocalizedStringResource {
            LocalizedStringResource("system.duplicateGesture", defaultValue: "Duplicate gesture ID in \(name).", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func overlappingGestures(_ name: String) -> LocalizedStringResource {
            LocalizedStringResource("system.overlappingGestures", defaultValue: "Overlapping gestures in \(name).", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func invalidGeometry(_ name: String) -> LocalizedStringResource {
            LocalizedStringResource("system.invalidGeometry", defaultValue: "Invalid gesture geometry in \(name).", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func invalidSensitivity(_ name: String) -> LocalizedStringResource {
            LocalizedStringResource("system.invalidSensitivity", defaultValue: "Invalid control sensitivity in \(name).", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func invalidDetents(_ name: String) -> LocalizedStringResource {
            LocalizedStringResource("system.invalidDetents", defaultValue: "Invalid detents in \(name).", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static func invalidGestureAction(_ id: String, _ name: String) -> LocalizedStringResource {
            LocalizedStringResource("system.invalidGestureAction", defaultValue: "Invalid action \(id) in \(name).", table: "System", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
    }
    enum Enums {
        static var localCommand: LocalizedStringResource {
            LocalizedStringResource("enums.localCommand", defaultValue: "Local Command", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var splitClip: LocalizedStringResource {
            LocalizedStringResource("enums.splitClip", defaultValue: "Split", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var rippleDelete: LocalizedStringResource {
            LocalizedStringResource("enums.rippleDelete", defaultValue: "Ripple Delete", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var rippleTrimStart: LocalizedStringResource {
            LocalizedStringResource("enums.rippleTrimStart", defaultValue: "Trim Start to Playhead", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var rippleTrimEnd: LocalizedStringResource {
            LocalizedStringResource("enums.rippleTrimEnd", defaultValue: "Trim End to Playhead", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var addMarker: LocalizedStringResource {
            LocalizedStringResource("enums.addMarker", defaultValue: "Add Marker", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var shuttleReverse: LocalizedStringResource {
            LocalizedStringResource("enums.shuttleReverse", defaultValue: "Shuttle reverse", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shuttleStop: LocalizedStringResource {
            LocalizedStringResource("enums.shuttleStop", defaultValue: "Shuttle stop", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shuttleForward: LocalizedStringResource {
            LocalizedStringResource("enums.shuttleForward", defaultValue: "Shuttle forward", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var enterFullScreen: LocalizedStringResource {
            LocalizedStringResource("enums.enterFullScreen", defaultValue: "Enter Full Screen", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var exitFullScreen: LocalizedStringResource {
            LocalizedStringResource("enums.exitFullScreen", defaultValue: "Exit Full Screen", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var windowCommand: LocalizedStringResource {
            LocalizedStringResource("enums.windowCommand", defaultValue: "Window command", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var brightnessControl: LocalizedStringResource {
            LocalizedStringResource("enums.brightnessControl", defaultValue: "Brightness Control", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var volumeControl: LocalizedStringResource {
            LocalizedStringResource("enums.volumeControl", defaultValue: "Volume Control", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var keyboardShortcut: LocalizedStringResource {
            LocalizedStringResource("enums.keyboardShortcut", defaultValue: "Keyboard Shortcut", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var launchApplication: LocalizedStringResource {
            LocalizedStringResource("enums.launchApplication", defaultValue: "Launch Application", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var openURL: LocalizedStringResource {
            LocalizedStringResource("enums.openURL", defaultValue: "Open URL", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var shellCommand: LocalizedStringResource {
            LocalizedStringResource("enums.shellCommand", defaultValue: "Run Shell Command", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var appleScript: LocalizedStringResource {
            LocalizedStringResource("enums.appleScript", defaultValue: "Run AppleScript", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var macOSShortcut: LocalizedStringResource {
            LocalizedStringResource("enums.macOSShortcut", defaultValue: "Run macOS Shortcut", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var raycastCommand: LocalizedStringResource {
            LocalizedStringResource("enums.raycastCommand", defaultValue: "Run Raycast Command", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var compact: LocalizedStringResource {
            LocalizedStringResource("enums.compact", defaultValue: "Compact", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var balanced: LocalizedStringResource {
            LocalizedStringResource("enums.balanced", defaultValue: "Balanced", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var roomy: LocalizedStringResource {
            LocalizedStringResource("enums.roomy", defaultValue: "Roomy", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var top: LocalizedStringResource {
            LocalizedStringResource("enums.top", defaultValue: "Top", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var bottom: LocalizedStringResource {
            LocalizedStringResource("enums.bottom", defaultValue: "Bottom", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var left: LocalizedStringResource {
            LocalizedStringResource("enums.left", defaultValue: "Left", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var right: LocalizedStringResource {
            LocalizedStringResource("enums.right", defaultValue: "Right", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var center: LocalizedStringResource {
            LocalizedStringResource("enums.center", defaultValue: "Center", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var topHalf: LocalizedStringResource {
            LocalizedStringResource("enums.topHalf", defaultValue: "Top Half", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var topTwoThirds: LocalizedStringResource {
            LocalizedStringResource("enums.topTwoThirds", defaultValue: "Top Two Thirds", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var bottomHalf: LocalizedStringResource {
            LocalizedStringResource("enums.bottomHalf", defaultValue: "Bottom Half", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var bottomTwoThirds: LocalizedStringResource {
            LocalizedStringResource("enums.bottomTwoThirds", defaultValue: "Bottom Two Thirds", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var leftThird: LocalizedStringResource {
            LocalizedStringResource("enums.leftThird", defaultValue: "Left Third", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var leftHalf: LocalizedStringResource {
            LocalizedStringResource("enums.leftHalf", defaultValue: "Left Half", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var leftTwoThirds: LocalizedStringResource {
            LocalizedStringResource("enums.leftTwoThirds", defaultValue: "Left Two Thirds", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var rightThird: LocalizedStringResource {
            LocalizedStringResource("enums.rightThird", defaultValue: "Right Third", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var rightHalf: LocalizedStringResource {
            LocalizedStringResource("enums.rightHalf", defaultValue: "Right Half", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var rightTwoThirds: LocalizedStringResource {
            LocalizedStringResource("enums.rightTwoThirds", defaultValue: "Right Two Thirds", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var topLeftQuarter: LocalizedStringResource {
            LocalizedStringResource("enums.topLeftQuarter", defaultValue: "Top Left ¼", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var topRightQuarter: LocalizedStringResource {
            LocalizedStringResource("enums.topRightQuarter", defaultValue: "Top Right ¼", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var bottomLeftQuarter: LocalizedStringResource {
            LocalizedStringResource("enums.bottomLeftQuarter", defaultValue: "Bottom Left ¼", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var bottomRightQuarter: LocalizedStringResource {
            LocalizedStringResource("enums.bottomRightQuarter", defaultValue: "Bottom Right ¼", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var centerThird: LocalizedStringResource {
            LocalizedStringResource("enums.centerThird", defaultValue: "Center Third", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var centerHalf: LocalizedStringResource {
            LocalizedStringResource("enums.centerHalf", defaultValue: "Center Half", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var centerWindow: LocalizedStringResource {
            LocalizedStringResource("enums.centerWindow", defaultValue: "Center, Keep Size", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var fillScreen: LocalizedStringResource {
            LocalizedStringResource("enums.fillScreen", defaultValue: "Fill Work Area", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var restore: LocalizedStringResource {
            LocalizedStringResource("enums.restore", defaultValue: "Restore", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var openFinder: LocalizedStringResource {
            LocalizedStringResource("enums.openFinder", defaultValue: "Open Finder", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var openChatGPT: LocalizedStringResource {
            LocalizedStringResource("enums.openChatGPT", defaultValue: "Open ChatGPT", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var screenshot: LocalizedStringResource {
            LocalizedStringResource("enums.screenshot", defaultValue: "Screenshot", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var volume: LocalizedStringResource {
            LocalizedStringResource("enums.volume", defaultValue: "Volume", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var brightness: LocalizedStringResource {
            LocalizedStringResource("enums.brightness", defaultValue: "Brightness", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var previousPage: LocalizedStringResource {
            LocalizedStringResource("enums.previousPage", defaultValue: "Back", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var nextPage: LocalizedStringResource {
            LocalizedStringResource("enums.nextPage", defaultValue: "Forward", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var previousTab: LocalizedStringResource {
            LocalizedStringResource("enums.previousTab", defaultValue: "Previous tab", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var nextTab: LocalizedStringResource {
            LocalizedStringResource("enums.nextTab", defaultValue: "Next tab", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var zoomOut: LocalizedStringResource {
            LocalizedStringResource("enums.zoomOut", defaultValue: "Zoom out", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var zoomIn: LocalizedStringResource {
            LocalizedStringResource("enums.zoomIn", defaultValue: "Zoom in", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var newTab: LocalizedStringResource {
            LocalizedStringResource("enums.newTab", defaultValue: "New Tab", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var closeTab: LocalizedStringResource {
            LocalizedStringResource("enums.closeTab", defaultValue: "Close Tab", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var newWindow: LocalizedStringResource {
            LocalizedStringResource("enums.newWindow", defaultValue: "New Window", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var quickLook: LocalizedStringResource {
            LocalizedStringResource("enums.quickLook", defaultValue: "Quick Look", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var openTerminalHere: LocalizedStringResource {
            LocalizedStringResource("enums.openTerminalHere", defaultValue: "Open Terminal Here", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var copyPath: LocalizedStringResource {
            LocalizedStringResource("enums.copyPath", defaultValue: "Copy Path", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var enclosingFolder: LocalizedStringResource {
            LocalizedStringResource("enums.enclosingFolder", defaultValue: "Enclosing Folder", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var openTerminal: LocalizedStringResource {
            LocalizedStringResource("enums.openTerminal", defaultValue: "Open Terminal", table: "Enums", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
    }
    enum Onboarding {
        static var beginSetup: LocalizedStringResource {
            LocalizedStringResource("onboarding.beginSetup", defaultValue: "Set up Spira", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var learn: LocalizedStringResource {
            LocalizedStringResource("onboarding.learn", defaultValue: "Discover", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var access: LocalizedStringResource {
            LocalizedStringResource("onboarding.access", defaultValue: "Allow access", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var connect: LocalizedStringResource {
            LocalizedStringResource("onboarding.connect", defaultValue: "Check touch", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var progress: LocalizedStringResource {
            LocalizedStringResource("onboarding.progress", defaultValue: "Setup progress", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var illustration: LocalizedStringResource {
            LocalizedStringResource("onboarding.illustration", defaultValue: "Illustration", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var dialPreview: LocalizedStringResource {
            LocalizedStringResource("onboarding.dialPreview", defaultValue: "Rotate two fingers to choose an action", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var permissionMissingHelp: LocalizedStringResource {
            LocalizedStringResource("onboarding.permissionMissingHelp", defaultValue: "If Spira is missing, use the permission button first. If needed, add the installed Spira app with the + button in System Settings.", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var waitingAccess: LocalizedStringResource {
            LocalizedStringResource("onboarding.waitingAccess", defaultValue: "Enable both permissions to continue, or browse settings first.", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var waitingTouch: LocalizedStringResource {
            LocalizedStringResource("onboarding.waitingTouch", defaultValue: "Touch the trackpad to continue.", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var connectionHelp: LocalizedStringResource {
            LocalizedStringResource("onboarding.connectionHelp", defaultValue: "We are waiting for the input connection. Check the details below if it does not appear.", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var contactSuccess: LocalizedStringResource {
            LocalizedStringResource("onboarding.contactSuccess", defaultValue: "Touch received", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var menuReturn: LocalizedStringResource {
            LocalizedStringResource("onboarding.menuReturn", defaultValue: "Come back anytime", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var menuReturnHelp: LocalizedStringResource {
            LocalizedStringResource("onboarding.menuReturnHelp", defaultValue: "Click the Spira icon in your menu bar to reopen this window. If you hide the icon in Settings, reopen Spira from Applications.", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }

        static var preparing: LocalizedStringResource {
            LocalizedStringResource("onboarding.preparing", defaultValue: "Preparing Spira…", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var welcome: LocalizedStringResource {
            LocalizedStringResource("onboarding.welcome", defaultValue: "Welcome to Spira", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var welcomeHelp: LocalizedStringResource {
            LocalizedStringResource("onboarding.welcomeHelp", defaultValue: "Bring everyday actions to your trackpad, with edge gestures and a two-finger dial.", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var permissions: LocalizedStringResource {
            LocalizedStringResource("onboarding.permissions", defaultValue: "Allow gesture control", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var repair: LocalizedStringResource {
            LocalizedStringResource("onboarding.repair", defaultValue: "Check permissions and connection", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var verify: LocalizedStringResource {
            LocalizedStringResource("onboarding.verify", defaultValue: "Try your trackpad", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var back: LocalizedStringResource {
            LocalizedStringResource("onboarding.back", defaultValue: "Back", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var startUsing: LocalizedStringResource {
            LocalizedStringResource("onboarding.startUsing", defaultValue: "Set up your gestures", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var next: LocalizedStringResource {
            LocalizedStringResource("onboarding.next", defaultValue: "Continue", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var monitoringSummary: LocalizedStringResource {
            LocalizedStringResource("onboarding.monitoringSummary", defaultValue: "Recognize trackpad gestures", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var accessibilitySummary: LocalizedStringResource {
            LocalizedStringResource("onboarding.accessibilitySummary", defaultValue: "Perform gesture actions", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var checkPermissions: LocalizedStringResource {
            LocalizedStringResource("onboarding.checkPermissions", defaultValue: "Review permissions", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var connectTrackpad: LocalizedStringResource {
            LocalizedStringResource("onboarding.connectTrackpad", defaultValue: "Connect a supported trackpad, then try reconnecting.", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var reconnect: LocalizedStringResource {
            LocalizedStringResource("onboarding.reconnect", defaultValue: "Reconnect input", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var restartHelp: LocalizedStringResource {
            LocalizedStringResource("onboarding.restartHelp", defaultValue: "If access is enabled but gesture control is still disconnected, restart Spira and check again.", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var restart: LocalizedStringResource {
            LocalizedStringResource("onboarding.restart", defaultValue: "Restart Spira", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var debugPaused: LocalizedStringResource {
            LocalizedStringResource("onboarding.debugPaused", defaultValue: "Debug Mode is on: gestures can be recognized, but actions are paused.", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var notReady: LocalizedStringResource {
            LocalizedStringResource("onboarding.notReady", defaultValue: "Gestures are not ready yet. You can still edit your setup.", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
        static var checkSetup: LocalizedStringResource {
            LocalizedStringResource("onboarding.checkSetup", defaultValue: "Check setup", table: "Onboarding", locale: LocalizationContext.locale, bundle: .atURL(LocalizationContext.bundle.bundleURL))
        }
    }

}
