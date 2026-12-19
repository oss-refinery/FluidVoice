import Foundation

extension AIEnhancementSettingsViewModel {
    // MARK: - Custom cleanup services

    /// Providers a verified service can clean up dictation through: each verified
    /// with at least one model to run. The provider of the user's choice comes
    /// first, so the default cleanup route and the named service never disagree.
    func cleanupServices() -> [DictationProviderRoute.CleanupService] {
        DictationProviderRoute.cleanupServices(
            settings: self.settings,
            verifiedProviderIDs: self.verifiedPromptProviders().map(\.id),
            selectedProviderID: self.settings.selectedProviderID,
            displayName: self.providerDisplayName(for:),
            models: self.models(for:)
        )
    }

    /// Turns every dictation shortcut into the default prompt, so cleanup follows
    /// the provider the picker chose. An "only listed apps" scope with no bindings
    /// would silence every app, so it widens to all apps, like the Smart choice.
    /// The provider becomes the selected one too, so the `.default` route resolves
    /// to it: a stale default configuration would otherwise keep the route pinned
    /// elsewhere and nothing would apply.
    func routeDictationThroughProvider(providerID: String) {
        let trimmed = providerID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            self.settings.selectedProviderID = trimmed
            self.selectedProviderID = trimmed
            self.handleProviderChange(trimmed)
            if (self.selectedModelByProvider[self.providerKey(for: trimmed)] ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            {
                self.selectModel(self.models(for: trimmed).first ?? "", for: trimmed)
            }
            var defaultConfiguration = self.settings.dictationPromptConfiguration(for: .default)
            defaultConfiguration.providerID = ""
            defaultConfiguration.modelName = ""
            self.settings.setDictationPromptConfiguration(defaultConfiguration, for: .default)
        }
        for slot in SettingsStore.DictationShortcutSlot.allCases {
            self.settings.setDictationPromptSelection(.default, for: slot)
        }
        if self.settings.promptRoutingScope(for: .dictate) == .selectedAppsOnly,
           self.settings.appPromptBindings(for: .dictate).isEmpty
        {
            self.settings.setPromptRoutingScope(.allApps, for: .dictate)
        }
        self.refreshPromptSelectionState()
    }

    /// Whether cleanup for dictation already runs through the provider: any dictation
    /// shortcut resolves to it and the gate accepts the route today.
    func cleanupRunsThrough(_ providerID: String) -> Bool {
        let trimmed = providerID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return SettingsStore.DictationShortcutSlot.allCases.contains { slot in
            DictationProviderRoute.cleanupRunsThrough(
                settings: self.settings,
                providerID: trimmed,
                selection: self.dictationPromptSelection(for: slot)
            )
        }
    }
}
