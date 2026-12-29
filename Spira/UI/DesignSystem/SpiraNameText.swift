import SwiftUI

struct SpiraNameText: View {
    let resource: LocalizedStringResource?
    let value: String
    let emptyResource: LocalizedStringResource
    init(_ action: SpiraAction) { resource = action.nameResource; value = action.displayName; emptyResource = L10n.Settings.unnamedAction }
    var body: some View {
        if let resource { Text(resource) }
        else if value.isEmpty { Text(emptyResource) }
        else { Text(verbatim: value) }
    }
}
