import SwiftUI

/// Shared page chrome has no routing or persistence state. Containers supply intent.
enum SpiraChromeDensity {
    case standard, compact
    var horizontalInset: CGFloat { self == .compact ? 16 : 24 }
    var minimumHeaderHeight: CGFloat { self == .compact ? 36 : 44 }
}

struct SpiraPageHeader<Title: View, Actions: View>: View {
    private let title: Title
    let back: (() -> Void)?
    var density: SpiraChromeDensity
    @ViewBuilder let actions: () -> Actions
    init(back: (() -> Void)? = nil, density: SpiraChromeDensity = .standard, @ViewBuilder title: () -> Title,
         @ViewBuilder actions: @escaping () -> Actions) {
        self.title = title(); self.back = back; self.density = density; self.actions = actions
    }
    var body: some View {
        HStack(spacing: 8) {
            if let back {
                Button(action: back) {
                    Image(systemName: "chevron.left")
                        .frame(width: 36, height: 36).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(L10n.Settings.back)
                .keyboardShortcut("[", modifiers: .command)
            }
            title.font(.headline).accessibilityAddTraits(.isHeader).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            actions()
        }
        .frame(maxWidth: .infinity, minHeight: density.minimumHeaderHeight, alignment: .leading)
    }
}
extension SpiraPageHeader where Title == Text {
    init(_ title: LocalizedStringResource, back: (() -> Void)? = nil, density: SpiraChromeDensity = .standard,
         @ViewBuilder actions: @escaping () -> Actions) {
        self.init(back: back, density: density, title: { Text(title) }, actions: actions)
    }
    init(verbatim title: String, back: (() -> Void)? = nil, density: SpiraChromeDensity = .standard,
         @ViewBuilder actions: @escaping () -> Actions) {
        self.init(back: back, density: density, title: { Text(verbatim: title) }, actions: actions)
    }
}
extension SpiraPageHeader where Title == Text, Actions == EmptyView {
    init(_ title: LocalizedStringResource, back: (() -> Void)? = nil, density: SpiraChromeDensity = .standard) {
        self.init(title, back: back, density: density) { EmptyView() }
    }
    init(verbatim title: String, back: (() -> Void)? = nil, density: SpiraChromeDensity = .standard) {
        self.init(verbatim: title, back: back, density: density) { EmptyView() }
    }
}

/// Search/list state and selection semantics belong to the caller. The footer stays outside scrolling content.
struct SpiraPickerSurface<Header: View, Content: View, Footer: View>: View {
    var width: CGFloat? = 340
    @ViewBuilder let header: () -> Header
    @ViewBuilder let content: () -> Content
    @ViewBuilder let footer: () -> Footer
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header().padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 8)
            content().padding(.horizontal, 16).padding(.bottom, 16)
            footer()
        }
        .frame(width: width)
        .foregroundStyle(SpiraColors.contentPrimary).tint(SpiraColors.accentContent)
        .background(SpiraColors.surface)
    }
}
extension SpiraPickerSurface where Footer == EmptyView {
    init(width: CGFloat? = 340, @ViewBuilder header: @escaping () -> Header, @ViewBuilder content: @escaping () -> Content) {
        self.width = width; self.header = header; self.content = content; self.footer = { EmptyView() }
    }
}

/// Inspector selection is not a push route. Only its title, summary and accessories are shared.
struct SpiraInspectorHeader<Title: View, Summary: View, Actions: View>: View {
    let systemImage: String
    @ViewBuilder let title: () -> Title
    @ViewBuilder let summary: () -> Summary
    @ViewBuilder let actions: () -> Actions
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: systemImage).foregroundStyle(SpiraColors.accentContent).accessibilityHidden(true)
                title().font(.headline).accessibilityAddTraits(.isHeader).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                actions()
            }.frame(minHeight: 36, alignment: .leading)
            summary().font(.caption).foregroundStyle(SpiraColors.contentSecondary)
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SpiraContextHeader<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        HStack(spacing: 8, content: content)
            .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24).padding(.vertical, 8)
            .accessibilityElement(children: .combine)
    }
}

struct SpiraActionBar<Leading: View, Actions: View>: View {
    var isBusy = false
    var density: SpiraChromeDensity = .standard
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let actions: () -> Actions
    @Environment(\.settingsSurfaceHierarchy) private var surface
    var body: some View {
        HStack(spacing: 12) {
            if isBusy { ProgressView().controlSize(.small) }
            leading()
            Spacer(minLength: 12)
            actions()
        }
        .padding(.horizontal, density.horizontalInset).padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(surface.background)
        .overlay(alignment: .top) { Rectangle().fill(SpiraColors.separator).frame(height: 1).accessibilityHidden(true) }
        .disabled(isBusy)
    }
}
extension SpiraActionBar where Leading == EmptyView {
    init(isBusy: Bool = false, density: SpiraChromeDensity = .standard, @ViewBuilder actions: @escaping () -> Actions) {
        self.isBusy = isBusy; self.density = density; self.leading = { EmptyView() }; self.actions = actions
    }
}

/// Review layout and submission feedback. The feature owns the decision and write lifecycle.
struct SpiraReviewSurface<Content: View, Confirmation: View>: View {
    let isBusy: Bool
    let error: Text?
    let cancel: () -> Void
    @ViewBuilder let content: () -> Content
    @ViewBuilder let confirmation: () -> Confirmation

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20, content: content)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(24)
            }
            .frame(maxHeight: .infinity)
            if let error {
                error.font(.caption)
                    .foregroundStyle(SpiraColors.warningContent)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
            }
            SpiraActionBar(isBusy: isBusy) {
                Button(L10n.Common.cancel, action: cancel).keyboardShortcut(.cancelAction)
                confirmation()
            }
        }
        .disabled(isBusy)
        .interactiveDismissDisabled(isBusy)
    }
}

#if DEBUG
#Preview("Page chrome · Sheet") {
    VStack(spacing: 0) {
        SpiraContextHeader { Text(L10n.Settings.globalProfile); Image(systemName: "chevron.right"); Text(L10n.Settings.dial) }
        SpiraPageHeader(L10n.Settings.chooseFunction, back: {}).padding(.horizontal, 24)
        Spacer()
        SpiraActionBar {
            Button(L10n.Common.cancel) {}
            Button(L10n.Common.save) {}.keyboardShortcut(.defaultAction)
        }
    }.frame(width: 560, height: 620).background(SpiraColors.canvas)
}
#Preview("Page chrome · Detail") {
    VStack { SpiraPageHeader(L10n.Settings.dialQuickConfiguration, back: {}); Spacer() }
        .padding(16).frame(width: 380, height: 600).background(SpiraColors.surface)
}
#Preview("Chrome · Inspector") {
    VStack(spacing: 0) {
        SpiraInspectorHeader(systemImage: "bookmark") {
            Text(L10n.Settings.gestureTemplates)
        } summary: { Text(L10n.Settings.libraryGestureScope) } actions: { EmptyView() }
        Spacer()
        SpiraActionBar(density: .compact) { Button(L10n.Settings.applyTemplate) {} }
    }.frame(width: 340, height: 520).background(SpiraColors.surface)
}
#endif
