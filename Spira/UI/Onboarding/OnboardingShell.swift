import SwiftUI

/// Shared chrome for the guide and focused recovery. Page state and commands stay in their hosts.
struct OnboardingShell<Content: View, Actions: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let step: OnboardingPlan.Step
    var showsProgress = true
    var settled = false
    var blocked = false
    var message: String?
    @ViewBuilder var content: (Double) -> Content
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        OnboardingVisualStage(step: step, settled: settled, blocked: blocked) { time in
            VStack(spacing: 0) {
                header.padding(.horizontal, 32).padding(.vertical, 24)
                GeometryReader { viewport in
                    ScrollView {
                        ZStack {
                            content(time)
                                .id(step)
                                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 10)))
                        }
                            .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: step)
                            .frame(maxWidth: 620)
                            .padding(.horizontal, 32).padding(.vertical, 20)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: viewport.size.height)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
                if let message {
                    Text(verbatim: message).font(.callout).foregroundStyle(SpiraColors.dangerContent)
                        .padding(.horizontal, 32).accessibilityIdentifier("onboarding.error")
                }
                actions().controlSize(.large)
                    .padding(.horizontal, 32).padding(.top, 12).padding(.bottom, 24)
            }
        }
        .foregroundStyle(SpiraColors.contentPrimary).tint(SpiraColors.accentContent)
        .accessibilityIdentifier("onboarding.root")
    }

    private var header: some View {
        HStack {
            Label { Text(verbatim: "Spira").font(.headline) } icon: {
                Image(systemName: "circle.hexagongrid").foregroundStyle(SpiraColors.accentContent)
            }
            Spacer()
            if showsProgress {
                HStack(spacing: 8) {
                    ForEach(OnboardingPlan.Step.allCases, id: \.self) { item in
                        Capsule().fill(item == step ? SpiraColors.accentContent : SpiraColors.accentContent.opacity(0.18))
                            .frame(width: item == step ? 32 : 18, height: 3)
                    }
                }
                .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: step)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(L10n.Onboarding.progress))
                .accessibilityValue(Text(stepTitle))
            }
        }
    }
    private var stepTitle: LocalizedStringResource {
        switch step {
        case .welcome: L10n.Onboarding.learn
        case .permissions: L10n.Onboarding.access
        case .verification: L10n.Onboarding.connect
        }
    }
}
