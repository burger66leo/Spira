import SwiftUI

private struct SpiraWorkspaceSeparatorsKey: EnvironmentKey {
    static let defaultValue = true
}

private struct SpiraWorkspaceShowsDetailKey: EnvironmentKey {
    static let defaultValue = true
}

enum SpiraWorkspaceDetailPlacement { case trailing, trailingFullHeight }

private struct SpiraWorkspaceDetailPlacementKey: EnvironmentKey {
    static let defaultValue = SpiraWorkspaceDetailPlacement.trailing
}

extension EnvironmentValues {
    var spiraWorkspaceShowsDetail: Bool {
        get { self[SpiraWorkspaceShowsDetailKey.self] }
        set { self[SpiraWorkspaceShowsDetailKey.self] = newValue }
    }
    var spiraWorkspaceShowsSeparators: Bool {
        get { self[SpiraWorkspaceSeparatorsKey.self] }
        set { self[SpiraWorkspaceSeparatorsKey.self] = newValue }
    }

    var spiraWorkspaceDetailPlacement: SpiraWorkspaceDetailPlacement {
        get { self[SpiraWorkspaceDetailPlacementKey.self] }
        set { self[SpiraWorkspaceDetailPlacementKey.self] = newValue }
    }
}

/// Product-neutral layout. Features supply slots; the shell owns column geometry and separators.
/// No navigation state, profile storage, or gesture logic belongs here.
struct SpiraWorkspace<Sidebar: View, Content: View, Detail: View, Header: View, Footer: View, Navigation: View>: View {
    @Environment(\.spiraWorkspaceShowsSeparators) private var showsSeparators
    @Environment(\.spiraWorkspaceShowsDetail) private var showsDetail
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.spiraWorkspaceDetailPlacement) private var detailPlacement
    private var sidebarView: Sidebar
    private var contentView: Content
    private var detailView: Detail
    private var headerView: Header
    private var footerView: Footer
    private var navigationView: Navigation
    private var sidebarWidth: CGFloat?
    private var detailWidth: CGFloat?

    init() where Sidebar == EmptyView, Content == EmptyView, Detail == EmptyView,
                 Header == EmptyView, Footer == EmptyView, Navigation == EmptyView {
        sidebarView = EmptyView()
        contentView = EmptyView()
        detailView = EmptyView()
        headerView = EmptyView()
        footerView = EmptyView()
        navigationView = EmptyView()
    }

    private init(sidebar: Sidebar, content: Content, detail: Detail, header: Header, footer: Footer,
                 navigation: Navigation, sidebarWidth: CGFloat?, detailWidth: CGFloat?) {
        sidebarView = sidebar
        contentView = content
        detailView = detail
        headerView = header
        footerView = footer
        navigationView = navigation
        self.sidebarWidth = sidebarWidth
        self.detailWidth = detailWidth
    }

    func sidebar<V: View>(width: CGFloat? = nil, @ViewBuilder _ view: () -> V) -> SpiraWorkspace<V, Content, Detail, Header, Footer, Navigation> {
        .init(sidebar: view(), content: contentView, detail: detailView, header: headerView, footer: footerView,
              navigation: navigationView, sidebarWidth: width, detailWidth: detailWidth)
    }
    func content<V: View>(@ViewBuilder _ view: () -> V) -> SpiraWorkspace<Sidebar, V, Detail, Header, Footer, Navigation> {
        .init(sidebar: sidebarView, content: view(), detail: detailView, header: headerView, footer: footerView,
              navigation: navigationView, sidebarWidth: sidebarWidth, detailWidth: detailWidth)
    }
    func detail<V: View>(width: CGFloat? = nil, @ViewBuilder _ view: () -> V) -> SpiraWorkspace<Sidebar, Content, V, Header, Footer, Navigation> {
        .init(sidebar: sidebarView, content: contentView, detail: view(), header: headerView, footer: footerView,
              navigation: navigationView, sidebarWidth: sidebarWidth, detailWidth: width)
    }
    func header<V: View>(@ViewBuilder _ view: () -> V) -> SpiraWorkspace<Sidebar, Content, Detail, V, Footer, Navigation> {
        .init(sidebar: sidebarView, content: contentView, detail: detailView, header: view(), footer: footerView,
              navigation: navigationView, sidebarWidth: sidebarWidth, detailWidth: detailWidth)
    }
    func footer<V: View>(@ViewBuilder _ view: () -> V) -> SpiraWorkspace<Sidebar, Content, Detail, Header, V, Navigation> {
        .init(sidebar: sidebarView, content: contentView, detail: detailView, header: headerView, footer: view(),
              navigation: navigationView, sidebarWidth: sidebarWidth, detailWidth: detailWidth)
    }
    func bottomBar<V: View>(@ViewBuilder _ view: () -> V) -> SpiraWorkspace<Sidebar, Content, Detail, Header, Footer, V> {
        .init(sidebar: sidebarView, content: contentView, detail: detailView, header: headerView, footer: footerView,
              navigation: view(), sidebarWidth: sidebarWidth, detailWidth: detailWidth)
    }

    var body: some View {
        GeometryReader { geometry in
            let hasDetail = Detail.self != EmptyView.self && showsDetail
            let metrics = SpiraWorkspaceMetrics(size: geometry.size, sidebarWidth: sidebarWidth, detailWidth: detailWidth,
                hasSidebar: Sidebar.self != EmptyView.self, hasDetail: hasDetail)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    if Sidebar.self != EmptyView.self {
                        sidebarView.frame(width: metrics.sidebarWidth).frame(maxHeight: .infinity)
                        separator(vertical: true)
                    }
                    VStack(spacing: 0) {
                        if Header.self != EmptyView.self {
                            headerView.fixedSize(horizontal: false, vertical: true).layoutPriority(10)
                            separator(vertical: false)
                        }
                        HStack(spacing: 0) {
                            contentView.frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                            if hasDetail && detailPlacement == .trailing {
                                separator(vertical: true)
                                detailView.frame(width: metrics.detailWidth).frame(minHeight: 0, maxHeight: .infinity)
                            }
                        }.frame(minHeight: 0, maxHeight: .infinity)
                        if Footer.self != EmptyView.self {
                            separator(vertical: false)
                            footerView.fixedSize(horizontal: false, vertical: true).layoutPriority(10)
                        }
                    }.frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    // This inspector owns its right column, outside the content header/footer.
                    if hasDetail && detailPlacement == .trailingFullHeight {
                        separator(vertical: true)
                        detailView.frame(width: metrics.detailWidth).frame(minHeight: 0, maxHeight: .infinity)
                            .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                    }
                }.frame(minHeight: 0, maxHeight: .infinity)
                if Navigation.self != EmptyView.self {
                    separator(vertical: false)
                    navigationView.fixedSize(horizontal: false, vertical: true).layoutPriority(100)
                }
            }
            .environment(\.spiraWorkspaceMetrics, metrics)
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
            .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: showsDetail)
        }.background(SpiraColors.canvas)
    }

    private func separator(vertical: Bool) -> some View {
        Rectangle().fill(SpiraColors.separator)
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
            .opacity(showsSeparators ? 1 : 0)
            .accessibilityHidden(true)
    }
}
