import SwiftUI
import SpiraExtensionKit

struct RaycastActionEditor: View {
    @Binding var link: String
    let needsLocalSetup: Bool
    let transport: RaycastConnectionTransport
    let onUseSuggestedName: (String) -> Void
    @State private var draft: RaycastEditorDraft
    @State private var optionFailure = false
    @State private var result: RaycastConnectionTestResult?
    @State private var status: RaycastConnectionStatus = .unavailable
    @State private var advancedExpanded: Bool

    init(link: Binding<String>, needsLocalSetup: Bool, transport: RaycastConnectionTransport,
         onUseSuggestedName: @escaping (String) -> Void, advancedExpanded: Bool = false) {
        _link = link
        self.needsLocalSetup = needsLocalSetup
        self.transport = transport
        self.onUseSuggestedName = onUseSuggestedName
        _draft = State(initialValue: RaycastEditorDraft(link: link.wrappedValue))
        _advancedExpanded = State(initialValue: advancedExpanded)
    }

    private var isValid: Bool { (try? RaycastDeeplink(link)) != nil }
    private var canTest: Bool {
        guard transport.available, isValid else { return false }
        if case .installed = status { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if needsLocalSetup {
                Text(L10n.Settings.raycastNeedsSetup).foregroundStyle(SpiraColors.warningContent)
            }
            TextField(L10n.Settings.raycastDeeplink, text: $link, axis: .vertical)
                .lineLimit(2...5)
            Text(L10n.Settings.raycastHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            if !link.isEmpty {
                Text(isValid ? L10n.Settings.raycastValid : L10n.Settings.raycastInvalid)
                    .font(.caption)
                    .foregroundStyle(isValid ? SpiraColors.contentSecondary : SpiraColors.warningContent)
            }
            if let suggestion = RaycastEditorDraft.suggestedName(for: link) {
                HStack {
                    Text(verbatim: suggestion).textSelection(.enabled)
                    Spacer()
                    Button(L10n.Settings.raycastUseSuggestedName) { onUseSuggestedName(suggestion) }
                }
            }
            HStack {
                Text(status.titleResource).font(.caption)
                Spacer()
                if case .missing = status {
                    Button(L10n.Settings.raycastInstall) { transport.openInstall() }
                        .disabled(!transport.available)
                }
                Button(L10n.Settings.raycastCheckStatus) { status = transport.status() }
                    .disabled(!transport.available)
            }
            HStack {
                Button(L10n.Settings.raycastTestLaunch) {
                    result = transport.test(link)
                    status = transport.status()
                }.disabled(!canTest)
                if let result { Text(result.titleResource).font(.caption) }
            }
            Text(L10n.Settings.raycastTestHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            DisclosureGroup(L10n.Settings.raycastAdvanced, isExpanded: $advancedExpanded) {
                VStack(alignment: .leading, spacing: 10) {
                    SpiraSettingsSelectRow(title: L10n.Settings.raycastLaunchType, systemImage: "bolt",
                        options: ["", "userInitiated", "background"], selected: draft.launchType,
                        optionTitle: { $0 == "" ? L10n.Settings.raycastDefaultLaunch : $0 == "userInitiated" ? L10n.Settings.raycastUserInitiated : L10n.Settings.raycastBackground },
                        choose: { draft.launchType = $0 })
                    TextField(L10n.Settings.raycastArguments, text: $draft.argumentsJSON, axis: .vertical)
                        .lineLimit(2...5)
                    TextField(L10n.Settings.raycastContext, text: $draft.contextJSON, axis: .vertical)
                        .lineLimit(2...5)
                    Toggle(L10n.Settings.raycastIncludeFallback, isOn: $draft.includesFallbackText)
                    if draft.includesFallbackText {
                        TextField(L10n.Settings.raycastFallback, text: $draft.fallbackText, axis: .vertical)
                    }
                    Text(L10n.Settings.raycastOptionsHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                    Button(L10n.Settings.raycastApplyOptions) {
                        do {
                            let updated = try draft.replacingOptions(in: link)
                            optionFailure = false
                            link = updated
                        } catch { optionFailure = true }
                    }.disabled(!isValid)
                    if optionFailure {
                        Text(L10n.Settings.raycastOptionsInvalid).font(.caption).foregroundStyle(SpiraColors.warningContent)
                    }
                }.padding(.top, 8)
            }
        }
        .onAppear { status = transport.status() }
        .onChange(of: link) { _, next in
            draft = RaycastEditorDraft(link: next)
            optionFailure = false
            result = nil
        }
    }
}

extension RaycastConnectionStatus {
    var titleResource: LocalizedStringResource {
        switch self {
        case .unavailable: L10n.Settings.raycastUnavailable
        case .installed: L10n.Settings.raycastInstalled
        case .missing: L10n.Settings.raycastMissing
        }
    }
}

extension RaycastConnectionTestResult {
    var titleResource: LocalizedStringResource {
        switch self {
        case .requested: L10n.Settings.raycastRequested
        case .unavailable: L10n.Settings.raycastUnavailable
        case .invalid: L10n.Settings.raycastInvalid
        case .failed: L10n.Settings.raycastFailed
        case .suppressed: L10n.Settings.raycastSuppressed
        }
    }
}

#Preview {
    RaycastActionEditor(link: .constant("raycast://extensions/raycast/system/search-menu-items"),
        needsLocalSetup: false, transport: .unavailable, onUseSuggestedName: { _ in })
        .padding(24).frame(width: 520)
}
