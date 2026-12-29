import SwiftUI

struct TemplateOperationGuideView: View {
    let guide: TemplateOperationGuide
    @State private var selectedID: Int?
    private var selected: TemplateOperationGuide.Entry? { guide.entries.first { $0.id == selectedID } ?? guide.entries.first }
    private var axis: GestureAxis { guide.axis ?? .horizontal }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.Settings.templateHowTo).font(.headline)
                Text(instruction).font(.subheadline).foregroundStyle(SpiraColors.contentSecondary)
                Text(L10n.Settings.templateCompatiblePositions).font(.caption.bold())
                Text(verbatim: guide.supportedRegions.map { String(localized: $0.title) }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                Text(guide.coverage == .wholeEdge ? L10n.Settings.templateWholeEdge : L10n.Settings.templateRegionAfterUse)
                    .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                if guide.axis == nil {
                    Text(L10n.Settings.templateRelativeAxis).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.Settings.templateZoneMap).font(.headline)
                if guide.mode == .stages {
                    Text(L10n.Settings.templateNearToFar).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                }
                if guide.mode == .stages || guide.mode == .tap { zoneDiagram }
                ForEach(guide.entries) { entry in
                    Button { selectedID = entry.id } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: entry.direction.map { axis.directionIcon($0) } ?? "hand.tap")
                                .frame(width: 20).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 5) {
                                operationLabel(entry).font(.subheadline.bold())
                                actionLabel(entry).font(.subheadline)
                                if let action = entry.action {
                                    if !action.isEnabled { Text(L10n.Common.disabled).font(.caption) }
                                    if case .needsLocalSetup = action.configuration {
                                        Text(L10n.Settings.notConfigured).font(.caption).foregroundStyle(SpiraColors.warningContent)
                                    }
                                }
                            }
                            Spacer(minLength: 0)
                            if selected?.id == entry.id { Image(systemName: "checkmark").accessibilityHidden(true) }
                        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(selected?.id == entry.id ? SpiraColors.accentContainer : SpiraColors.surfaceMuted,
                                        in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(selected?.id == entry.id ? .isSelected : [])
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private var zoneDiagram: some View {
        GeometryReader { proxy in
            let vertical = axis == .vertical
            let length = vertical ? proxy.size.height : proxy.size.width
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6).fill(SpiraColors.surfaceMuted)
                ForEach(guide.entries) { entry in
                    let range = diagramRange(entry)
                    let start = vertical ? 1 - range.upperBound : range.lowerBound
                    let span = range.upperBound - range.lowerBound
                    Button { selectedID = entry.id } label: {
                        Text(entry.ordinal, format: .number).font(.caption.bold())
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(selected?.id == entry.id ? SpiraColors.accentContainer : SpiraColors.accentFill.opacity(0.15),
                                        in: RoundedRectangle(cornerRadius: 4))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .accessibilityLabel(Text(L10n.Settings.zoneNumber(entry.ordinal)))
                        .accessibilityValue(Text(verbatim: entry.action?.displayName ?? String(localized: L10n.Settings.notConfigured)))
                        .frame(width: vertical ? proxy.size.width : max(0, length * span - 2),
                               height: vertical ? max(0, length * span - 2) : proxy.size.height)
                        .offset(x: vertical ? 0 : length * start, y: vertical ? length * start : 0)
                }
            }
        }.frame(height: axis == .vertical ? 180 : 40)
    }
    private func diagramRange(_ entry: TemplateOperationGuide.Entry) -> ClosedRange<Double> {
        if let lower = entry.lower, let upper = entry.upper { return lower...upper }
        if guide.mode == .tap { return 0...1 }
        let count = max(1, guide.entries.filter { $0.direction == entry.direction }.count)
        let width = 0.4 / Double(count)
        let near = 0.1 + Double(entry.ordinal - 1) * width
        if entry.direction?.isNegative == true { return (0.5 - near - width)...(0.5 - near) }
        return (0.5 + near)...(0.5 + near + width)
    }
    private var instruction: LocalizedStringResource {
        switch guide.mode {
        case .stages: L10n.Settings.templateStageInstruction
        case .shuttle: L10n.Settings.resolveShuttleHelp
        case .continuous: L10n.Settings.templateContinuousInstruction
        case .tap: L10n.Settings.templateTapInstruction
        }
    }
    @ViewBuilder private func operationLabel(_ entry: TemplateOperationGuide.Entry) -> some View {
        if let direction = entry.direction {
            HStack {
                Text(axis.directionTitle(direction))
                if guide.mode == .stages { Text(L10n.Settings.zoneNumber(entry.ordinal)) }
                if guide.mode == .continuous { Text(direction.isNegative ? L10n.Settings.templateDecrease : L10n.Settings.templateIncrease) }
            }
        } else {
            if guide.mode == .shuttle { Text(L10n.Enums.shuttleStop) }
            else { Text(L10n.Settings.zoneNumber(entry.ordinal)) }
            if let lower = entry.lower, let upper = entry.upper {
                Text(verbatim: lower.formatted(.percent.precision(.fractionLength(0)).locale(LocalizationContext.locale)) + " – " + upper.formatted(.percent.precision(.fractionLength(0)).locale(LocalizationContext.locale)))
                    .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            }
        }
    }
    @ViewBuilder private func actionLabel(_ entry: TemplateOperationGuide.Entry) -> some View {
        if let action = entry.action {
            HStack(spacing: 8) {
                SpiraSettingsIcon(action: action, size: 24, selected: selected?.id == entry.id).accessibilityHidden(true)
                SpiraNameText(action)
            }
        }
        else { Text(L10n.Settings.notConfigured) }
    }

}

#if DEBUG
#Preview("Template guide · Resolve Shuttle") {
    ScrollView {
        if let definition = (try! GestureSourceAdapter.definitions(from: AppPackageResources.resolve, locale: "en")).first {
            TemplateOperationGuideView(guide: .init(definition: definition)).padding(20)
        }
    }.frame(width: 360, height: 700).background(SpiraColors.surface)
}
#Preview("Template guide · Window stages") {
    ScrollView {
        if let definition = AppPackageResources.initialGestures.first(where: { $0.reference.gestureID == "split" }) {
            TemplateOperationGuideView(guide: .init(definition: definition)).padding(20)
        }
    }.frame(width: 360, height: 700).background(SpiraColors.surface)
}
#endif
