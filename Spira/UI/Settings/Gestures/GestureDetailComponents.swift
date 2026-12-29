import SwiftUI

/// Pages own gaps between groups; primitives own row targets and control insets.
enum GestureDetailMetrics {
    static let groupSpacing: CGFloat = 20
    static let rowSpacing: CGFloat = 8
    static let contentSpacing: CGFloat = 12
}

/// Shared preview selection scrolls once per explicit click, including repeated clicks.
struct DetailSelectionFocus<ID: Hashable>: ViewModifier {
    let selection: ID?
    let token: UUID?
    let enabled: Bool
    let proxy: ScrollViewProxy
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.task(id: enabled ? token : nil) {
            guard enabled, token != nil, let selection else { return }
            await Task.yield()
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                proxy.scrollTo(selection, anchor: .center)
            }
        }
    }
}

/// Ephemeral preview feedback shared by Stage and Dial rows, without configuration writes.
struct DetailSelectionHighlight: ViewModifier {
    let selected: Bool
    let token: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = false
    func body(content: Content) -> some View {
        content.background {
            RoundedRectangle(cornerRadius: 10)
                .fill(SpiraColors.accentContent.opacity(visible && selected ? 0.24 : selected ? 0.12 : 0))
        }
        .task(id: token) {
            guard selected, token != nil else { visible = false; return }
            visible = true
            do { try await Task.sleep(for: .milliseconds(280)) } catch { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.32)) { visible = false }
        }
        .onChange(of: selected) { _, selected in if !selected { visible = false } }
    }
}

/// Horizontal settings list left stages far-to-near and right stages near-to-far.
/// Command-stage editors share the same rows and selection feedback.
struct DirectionalStageRows<Content: View>: View {
    let count: Int
    let axis: GestureAxis
    let selectedStage: GestureStageSelection?
    let selectionToken: UUID?
    @ViewBuilder var content: (Int, Bool) -> Content

    private func direction(_ negative: Bool) -> LocalizedStringResource {
        axis.directionTitle(negative ? .negative : .positive)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(axis.screenDirections, id: \.self) { side in
                let negative = side.isNegative
                let indexes = Array(0..<max(0, count))
                let displayIndexes = axis == .horizontal && negative ? Array(indexes.reversed()) : indexes
                VStack(spacing: 2) {
                    ForEach(displayIndexes, id: \.self) { index in
                        content(index, negative)
                            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                            .modifier(DetailSelectionHighlight(selected: selectedStage == GestureStageSelection(index: index, negative: negative), token: selectionToken))
                            .id(GestureStageSelection(index: index, negative: negative))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 36)
                .background(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(SpiraColors.surface)
                        .frame(width: 28)
                        .overlay {
                            Image(systemName: axis.directionIcon(side))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(SpiraColors.contentSecondary)
                                .accessibilityLabel(direction(negative))
                                .accessibilityAddTraits(.isHeader)
                        }
                }
            }
        }
    }
}

/// Editing and review resolve each displayed stage from the same binding and action list.
struct GestureStageMappingRows<Content: View>: View {
    let binding: GestureBinding
    let actions: [SpiraAction]
    var selectedStage: GestureStageSelection? = nil
    var selectionToken: UUID? = nil
    @ViewBuilder var content: (Int, Bool, SpiraAction?) -> Content

    var body: some View {
        DirectionalStageRows(count: binding.stageCount, axis: binding.axis,
            selectedStage: selectedStage, selectionToken: selectionToken) { index, negative in
            let ids = negative ? binding.negativeActionIDs : binding.positiveActionIDs
            let action = ids.indices.contains(index) ? actions.first { $0.id == ids[index] } : nil
            content(index, negative, action)
        }
    }
}

/// Direction belongs to the group; each command keeps its ordinal and full readable title.
struct GestureStageCommandLabel: View {
    let index: Int
    let action: SpiraAction?
    var showsDisclosure = false
    var selected = false
    var body: some View {
        HStack(spacing: 8) {
            Text(index + 1, format: .number)
                .font(.caption.monospacedDigit().weight(.medium))
                .foregroundStyle(SpiraColors.contentSecondary)
                .frame(width: 22, height: 22)
                .background(SpiraColors.surface, in: RoundedRectangle(cornerRadius: 6))
                .accessibilityLabel(L10n.Settings.zoneNumber(index + 1))
            if let action {
                SpiraSettingsIcon(action: action, size: 24, selected: selected)
                    .accessibilityHidden(true)
            }
            Group {
                if let action { SpiraNameText(action) }
                else { Text(L10n.Settings.notConfigured) }
            }
            .font(.callout.weight(.medium))
            .foregroundStyle(SpiraColors.contentPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if showsDisclosure {
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(SpiraColors.contentTertiary).accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
        .padding(.horizontal, 6).padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

#if DEBUG
#Preview("Stage settings · Left 3–2–1 · Right 1–2–3") {
    @Previewable @State var selection: GestureStageSelection? = .init(index: 0, negative: true)
    ScrollView {
        DirectionalStageRows(count: 3, axis: .horizontal, selectedStage: selection, selectionToken: nil) { index, negative in
            Button { selection = .init(index: index, negative: negative) } label: {
                GestureStageCommandLabel(index: index, action: SpiraConfiguration.demo.actions[index % SpiraConfiguration.demo.actions.count])
            }.buttonStyle(.plain)
        }.padding(16)
    }.frame(width: 360, height: 640).background(SpiraColors.canvas)
}
#endif
