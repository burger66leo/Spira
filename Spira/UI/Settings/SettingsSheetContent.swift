import SwiftUI

struct SettingsSheetContent: View {
    let model: SettingsFeatureModel
    let sheet: SettingsFeatureModel.PresentedSheet
    private var configuration: SpiraConfiguration { model.configuration }
    var body: some View {
            switch sheet {
            case .operationUse(let context):
                PackageOperationUseView(context: context, error: model.message,
                    choose: { model.choosePackageOperationPlacement($0, context: context) }, close: model.dismissSheet)
            case .authorSource(let review):
                AuthorSourceReviewView(review: review, error: model.message, isSaving: model.isSaving,
                    save: { await model.confirmAuthorSource(review) }, close: model.dismissSheet)
            case .builtInPackageUpdates(let review):
                BuiltInPackageUpdateView(model: model, review: review)
            case .composition(let context):
                ActionCompositionView(context: context, dependencies: model.editorDependencies,
                    error: model.message, save: { await model.saveComposition($0, context: context) }, close: model.dismissSheet,
                    presets: configuration.savedActionPresets,
                    savePreset: { await model.saveActionPreset($0, name: $1, replacing: $2) },
                    renamePreset: { await model.renameActionPreset($0, name: $1) }, removePreset: model.removeActionPreset,
                    packageOperations: model.packageOperationChoices(for: context),
                    choosePackageOperation: { model.chooseEditorPackageOperation($0, context: context) })
                    .id(context.id)
            case .templateUse(let context):
                GestureUseView(context: context, error: model.message,
                    prepare: { await model.reviewTemplateUse(context, destination: $0, region: $1) },
                    save: { await model.confirmTemplateUse($0, context: context) },
                    finished: model.finishTemplateUse, close: model.dismissSheet,
                    unknownWriteRequest: { model.unknownWriteRequestID }, chooseApplication: model.chooseKitApplication,
                    isStale: model.configuration != context.previous || model.templateDefinitions != context.definitions,
                    refresh: { await model.refreshTemplateUse(context) })
                    .id(context.id)
            case .standaloneDialUse(let context):
                StandaloneDialUseView(model: model, context: context)
            case .appPresetUse(let context):
                GestureKitUseView(context: context, error: model.message,
                    localPathsInitiallyExpanded: model.localPathsInitiallyExpanded(for: context),
                    prepare: { await model.reviewAppPreset(context, choices: $0, paths: $1) },
                    save: { await model.confirmAppPreset($0, context: context) },
                    finished: model.finishAppPreset, close: model.dismissSheet, unknownWriteRequest: { model.unknownWriteRequestID }, chooseApplication: model.chooseKitApplication)
                    .id(context.id)
            }
    }
}
