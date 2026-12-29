import SwiftUI

struct CommandLineToolsSection: View {
    let model: CommandLineToolsModel
    private var title: LocalizedStringResource {
        switch model.value.state {
        case .notInstalled: L10n.Settings.cliNotInstalled
        case .installed: L10n.Settings.cliInstalled
        case .needsAttention: L10n.Settings.cliNeedsAttention
        }
    }
    private var help: LocalizedStringResource {
        switch model.value.manager {
        case .homebrew: L10n.Settings.cliHomebrewHelp
        case .external: L10n.Settings.cliExternalHelp
        case .spira, .none: L10n.Settings.cliInstallHelp
        }
    }
    private var needsAttention: Bool { model.failed || model.value.state == .needsAttention }

    var body: some View {
        SpiraSettingsSection(L10n.Settings.cliTools) {
            SpiraSettingsIconRow(systemImage: "terminal") {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.Settings.cliName).font(.body.weight(.medium))
                    Text(L10n.Settings.cliSummary).font(.caption)
                        .foregroundStyle(SpiraColors.contentSecondary)
                }
            } accessory: {
                HStack(spacing: 8) {
                    if model.busy { ProgressView().controlSize(.small) }
                    if model.value.state != .notInstalled {
                        Text(title).font(.caption)
                            .foregroundStyle(needsAttention ? SpiraColors.warningContent : SpiraColors.contentSecondary)
                    }
                    SpiraInformationButton(title: L10n.Settings.cliTools,
                        systemImage: needsAttention ? "exclamationmark.circle" : "info.circle",
                        isWarning: needsAttention, information: information)
                    if model.value.canInstall && model.value.state != .installed {
                        Button(model.value.state == .notInstalled ? L10n.Settings.cliInstall : L10n.Settings.cliRepair) {
                            Task { await model.install() }
                        }
                        .buttonStyle(.borderedProminent).controlSize(.regular)
                        .disabled(model.busy)
                    }
                }
            }
        }.task { await model.refresh() }
    }

    private var information: SpiraSettingsInformation {
        SpiraSettingsInformation {
            if model.failed {
                Text(L10n.Settings.cliFailure).foregroundStyle(SpiraColors.warningContent)
            }
            Text(help)
            if !model.value.entry.isEmpty {
                Text(verbatim: model.value.entry).font(.caption.monospaced())
                    .textSelection(.enabled)
            }
            if model.value.state == .installed {
                Divider()
                Text(L10n.Settings.cliTryCommand).foregroundStyle(SpiraColors.contentSecondary)
                HStack {
                    Text(verbatim: "spira version").font(.callout.monospaced())
                        .textSelection(.enabled)
                    Spacer(minLength: 8)
                    Button(action: model.copyVersion) {
                        Label(model.copiedVersion ? L10n.Settings.cliCommandCopied : L10n.Settings.cliCopyCommand,
                              systemImage: model.copiedVersion ? "checkmark" : "doc.on.doc")
                    }.buttonStyle(.borderless).disabled(model.busy)
                }
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(L10n.Settings.cliTerminalHelp).font(.caption)
                            .foregroundStyle(SpiraColors.contentSecondary)
                        if model.value.pathCommand != nil {
                            Button(model.copied ? L10n.Settings.cliPathCopied : L10n.Settings.cliCopyPath) {
                                model.copyPath()
                            }.disabled(model.busy)
                        }
                    }.padding(.top, 8)
                } label: { Text(L10n.Settings.cliPathHelp) }
                .font(.caption)
            }
        }
    }
}

#if DEBUG
#Preview("Command-line tools · Install") {
    CommandLineToolsSection(model: .init(value: .init(canInstall: true)))
        .padding(24).frame(width: 640)
}
#Preview("Command-line tools · Homebrew") {
    CommandLineToolsSection(model: .init(value: .init(state: .installed, manager: .homebrew, entry: "/opt/homebrew/bin/spira")))
        .padding(24).frame(width: 640)
}
#Preview("Command-line tools · Repair") {
    CommandLineToolsSection(model: .init(value: .init(state: .needsAttention, manager: .spira, entry: "/Users/example/.local/bin/spira", canInstall: true)))
        .padding(24).frame(width: 640)
}
#endif
