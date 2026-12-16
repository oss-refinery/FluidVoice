import SwiftUI

// MARK: - ContentView Onboarding Host

extension ContentView {
    var onboardingOnlyView: some View {
        OnboardingFlowView(
            currentStep: Binding(
                get: { self.settings.onboardingCurrentStep },
                set: { self.settings.onboardingCurrentStep = $0 }
            ),
            accessibilityEnabled: self.accessibilityEnabled,
            accessibilitySetupInProgress: self.didOpenAccessibilityPane,
            markAISkipped: {
                self.settings.onboardingAISkipped = true
                self.settings.setDictationPromptSelection(.off)
            },
            finishOnboarding: {
                self.completeOnboardingIfPossible()
            },
            finishOnboardingAtGettingStarted: {
                self.completeOnboardingIfPossible(selecting: .welcome)
            },
            finishOnboardingBySkipping: {
                // Skip leaves onboarding at once: no requirement checks, language and engine
                // stay at their defaults and remain configurable in Speech & AI.
                let origin = self.settings.analyticsOnboardingOrigin
                AnalyticsService.shared.recordOnboardingStepCompleted(.language, outcome: .skipped, origin: origin, completesFlow: true)
                self.completeOnboarding(selecting: .welcome)
            },
            openAccessibilitySettings: self.openAccessibilitySettings,
            restartApp: self.restartApp,
            menuBarManager: self.menuBarManager,
            activeShortcutRecordingTarget: self.$activeShortcutRecordingTarget,
            shortcutRecordingMessage: self.$shortcutRecordingMessage,
            theme: self.theme
        )
        .environmentObject(self.appServices)
        .ignoresSafeArea(.container, edges: .top)
    }
}