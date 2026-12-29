import SwiftUI

/// Apply normalized preferences at independently hosted live surfaces.
struct AppAppearanceScope<Content: View>: View {
    @State private var mode: AppAppearanceMode
    @State private var languageMode: AppLanguageMode
    private let preferences: PreferenceStore
    let content: Content
    private let appearanceOverride: ColorScheme?

    init(appearanceOverride: ColorScheme? = nil, preferences: PreferenceStore = .init(), @ViewBuilder content: () -> Content) {
        self.preferences = preferences
        _mode = State(initialValue: preferences.enumValue(.appearance, as: AppAppearanceMode.self))
        _languageMode = State(initialValue: preferences.enumValue(.language, as: AppLanguageMode.self))
        self.appearanceOverride = appearanceOverride
        self.content = content()
    }

    var body: some View {
        content.preferredColorScheme(appearanceOverride ?? mode.colorScheme)
            .environment(\.locale, languageMode.locale)
            .onAppear { AppLanguageComposition.apply(languageMode) }
            .onChange(of: languageMode) { AppLanguageComposition.apply(languageMode) }
            .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification, object: preferences.defaults).receive(on: RunLoop.main)) { _ in
                mode = preferences.enumValue(.appearance, as: AppAppearanceMode.self)
                languageMode = preferences.enumValue(.language, as: AppLanguageMode.self)
            }
    }
}
