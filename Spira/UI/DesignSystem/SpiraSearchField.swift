import SwiftUI

private struct SpiraSearchSurface<Content: View>: View {
    var focused = false
    @ViewBuilder let content: () -> Content
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(SpiraColors.contentSecondary).accessibilityHidden(true)
            content()
        }
        .padding(.horizontal, 12).frame(minHeight: 36)
        .background(SpiraColors.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).stroke(focused ? SpiraColors.accentContent : SpiraColors.separator, lineWidth: focused ? 2 : 1) }
        .padding(4)
    }
}

/// A real input and a navigation entry share geometry, without confusing their roles.
struct SpiraSearchField: View {
    let prompt: LocalizedStringResource
    @Binding var text: String
    var focusesOnAppear = false
    var supportsFindShortcut = false
    @Environment(\.spiraPageIsActive) private var pageIsActive
    @FocusState private var focused: Bool
    var body: some View {
        SpiraSearchSurface(focused: focused) {
            TextField(prompt, text: $text).textFieldStyle(.plain).focused($focused)
            if !text.isEmpty {
                Button { text = ""; focused = true } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(SpiraColors.contentSecondary)
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(L10n.Common.clearSearch)
            }
        }
        .background {
            if supportsFindShortcut && pageIsActive {
                Button(prompt) { focused = true }
                    .keyboardShortcut("f", modifiers: .command)
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .defaultFocus($focused, focusesOnAppear && pageIsActive, priority: .userInitiated)
        .task(id: pageIsActive) {
            guard pageIsActive else { focused = false; return }
            guard focusesOnAppear else { return }
            // Covered pages cancel pending focus; returning waits for the slide to finish.
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            focused = true
        }
    }
}

struct SpiraSearchEntry: View {
    let prompt: LocalizedStringResource
    let query: String
    var body: some View {
        SpiraSearchSurface {
            Group {
                if query.isEmpty { Text(prompt) } else { Text(verbatim: query) }
            }.foregroundStyle(SpiraColors.contentSecondary)
            Spacer(minLength: 0)
        }.contentShape(Rectangle())
    }
}

#if DEBUG
#Preview("Search · Shared field and entry") {
    @Previewable @State var query = ""
    VStack(spacing: 16) {
        SpiraSearchEntry(prompt: L10n.Settings.searchFunctions, query: query)
        SpiraSearchField(prompt: L10n.Settings.searchFunctions, text: $query)
    }.padding(20).frame(width: 560).background(SpiraColors.canvas)
}
#endif
