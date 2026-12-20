import SwiftUI

/// Keep the model list stable while the user tries different dictation languages.
struct SpeechModelPickerContent {
    let models: [SettingsStore.SpeechModel]
    let recommended: SettingsStore.SpeechModel?
    let languageID: String

    init(languageID: String, memoryBytes: UInt64?, availableModels: [SettingsStore.SpeechModel] = SettingsStore.SpeechModel.availableModels, activeModel: SettingsStore.SpeechModel? = nil, customConfigured: Bool = false) {
        // The custom service enters the list only once it is configured (or is the active
        // model); until then it is set up through the dialog outside the list.
        let models = availableModels.filter { $0 == activeModel || ($0 == .customOpenAI && customConfigured) || !VoiceEngineLanguageCatalog.languages(supportedBy: $0, availableModels: availableModels).isEmpty }
        let recommended = memoryBytes.flatMap {
            DashboardModelRecommendationPolicy.speechModel(memoryBytes: $0, language: languageID, available: models)
        }
        self.languageID = languageID
        self.recommended = recommended
        self.models = models.filter { $0 == recommended } + models.filter { $0 != recommended }
    }
}

struct SpeechModelPicker: View {
    @Environment(\.theme) private var theme
    @ObservedObject var viewModel: VoiceEngineSettingsViewModel
    @ObservedObject var settings: SettingsStore
    let memoryBytes: UInt64?
    let close: () -> Void
    @State private var content: SpeechModelPickerContent?
    @State private var selectedModel: SettingsStore.SpeechModel
    @State private var drafts: [SettingsStore.SpeechModel: VoiceEngineLanguageRoute.LanguageBinding] = [:]
    @State private var choices: [SettingsStore.SpeechModel: [VoiceEngineLanguageRoute.LanguageBinding]] = [:]
    @State private var fastModeOffer: CohereFastModeOffer?
    @State private var removalTarget: SettingsStore.SpeechModel?
    @State private var sort = ModelPickerSort.suggested
    @State private var showsCustomServiceConfiguration = false
    /// Mirrors the custom service's configuration flag so its list row and footer refresh when
    /// the configuration dialog saves.
    @State private var customConfigured = SettingsStore.shared.customOpenAIASRIsConfigured

    init(viewModel: VoiceEngineSettingsViewModel, settings: SettingsStore, memoryBytes: UInt64?, close: @escaping () -> Void) {
        self.viewModel = viewModel
        self.settings = settings
        self.memoryBytes = memoryBytes
        self.close = close
        self._selectedModel = State(initialValue: settings.selectedSpeechModel)
    }

    private var language: VoiceEngineLanguageRoute.LanguageBinding {
        self.drafts[self.selectedModel] ?? VoiceEngineLanguageCatalog.binding(for: self.selectedModel, settings: self.settings)
    }

    private static let columns = ModelPickerColumns(first: "Speed", second: "Accuracy")

    private var rows: [ModelPickerRow] {
        let allowed = self.viewModel.providerFilter == .all ? nil : Set(self.viewModel.filteredSpeechModels)
        return (self.content?.models ?? []).filter { allowed?.contains($0) ?? true }.map { model in
            ModelPickerRow(
                id: model.id,
                name: model.humanReadableName,
                logo: .speech(model),
                firstValue: Int((model.speedPercent * 100).rounded()),
                secondValue: Int((model.accuracyPercent * 100).rounded()),
                badge: model.isNew ? "New" : nil,
                isInUse: model == self.settings.selectedSpeechModel && self.viewModel.isSpeechModelInstalled(model),
                tag: model == self.content?.recommended ? .recommended : nil
            )
        }
    }

    /// The configuration entry below the list, shown while the custom service has no
    /// settings yet. It sits outside the rows, so the provider filter never hides it.
    @ViewBuilder
    private var customServiceEntry: some View {
        if !self.customConfigured {
            ModelPickerListNote(text: "Not in the list yet — configure your own service to add it.")
            Button {
                self.showsCustomServiceConfiguration = true
            } label: {
                HStack(spacing: self.theme.metrics.spacing.sm + 2) {
                    Image(systemName: "plus.circle")
                    Text("Add custom service…")
                        .fluidText(.rowTitle)
                        .foregroundStyle(self.theme.look.text)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, self.theme.metrics.spacing.lg)
                .padding(.vertical, self.theme.metrics.spacing.sm + 1)
            }
            .fluidSelectableRow(isSelected: false)
            .accessibilityLabel("Add custom service")
        }
    }

    var body: some View {
        let rows = self.sort.apply(self.rows)
        let best = ModelPickerColumns.bestValues(rows)
        ModelPickerSheet(title: "Speech model", close: self.close) {
            if let memory = self.memoryText { Text("This Mac: \(memory) ·") }
            FluidDropdownPicker("Provider", selectedTitle: self.viewModel.providerFilter == .all ? "All providers" : self.viewModel.providerFilter.displayName, selection: self.$viewModel.providerFilter) {
                ForEach(SpeechProviderFilter.allCases) { Text($0.displayName).tag($0) }
            }
            .fluidDropdownStyle(appearance: .text)
            Text("Sort by:")
            ModelPickerSortMenu(columns: Self.columns, sort: self.$sort, offersProvider: true)
        } notice: {
            EmptyView()
        } list: {
            ModelPickerListHeader(columns: Self.columns)
            ForEach(rows) { row in
                ModelPickerRowView(row: row, columns: Self.columns, best: best, isSelected: row.id == self.selectedModel.id, isFirst: row.id == rows.first?.id) {
                    if let model = SettingsStore.SpeechModel(rawValue: row.id) { self.selectedModel = model }
                }
            }
            self.customServiceEntry
        } detail: {
            if rows.isEmpty, self.content != nil {
                Text("No models match this provider.").fluidText(.body)
            } else if !rows.isEmpty {
                self.detail(self.selectedModel)
            }
        } footer: {
            if rows.isEmpty {
                Spacer()
                Button("Done", action: self.close).fluidAction(size: .large)
            } else {
                self.footer(self.selectedModel)
            }
        }
        .onChange(of: rows.map(\.id)) { _, ids in
            if !ids.contains(self.selectedModel.id), let id = ids.first, let model = SettingsStore.SpeechModel(rawValue: id) {
                self.selectedModel = model
            }
        }
        .cohereFastModeConfirmation(self.$fastModeOffer) { offer in
            guard offer.model == self.selectedModel else { return }
            self.viewModel.activateFastMode(offer, language: self.language)
        }
        .alert("Remove downloaded model?", isPresented: Binding(get: { self.removalTarget != nil }, set: { if !$0 { self.removalTarget = nil } }), presenting: self.removalTarget) { model in
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) { self.viewModel.deleteSpeechModel(model) }
        } message: { model in
            Text("This removes the files for \(model.humanReadableName) from this Mac.")
        }
        .fluidPopup(isPresented: self.$showsCustomServiceConfiguration) {
            CustomServiceConfigurationPopup { self.showsCustomServiceConfiguration = false }
        }
        .onChange(of: self.settings.customOpenAIASRIsConfigured) { _, configured in
            // Saving in the configuration dialog puts the service into the list right away.
            guard configured, !self.customConfigured else { self.customConfigured = configured; return }
            self.customConfigured = true
            self.selectedModel = .customOpenAI
            guard let current = self.content else { return }
            self.content = SpeechModelPickerContent(
                languageID: current.languageID,
                memoryBytes: self.memoryBytes,
                availableModels: SettingsStore.SpeechModel.availableModels.filter { $0 == .customOpenAI } + current.models.filter { $0 != .customOpenAI },
                activeModel: self.settings.selectedSpeechModel,
                customConfigured: true
            )
        }
        .onAppear {
            self.viewModel.refreshCatalog()
            self.customConfigured = self.settings.customOpenAIASRIsConfigured
        }
        .task(id: self.memoryBytes) {
            let active = self.settings.selectedSpeechModel
            let language = VoiceEngineLanguageCatalog.boundLanguageID(settings: self.settings) ?? self.settings.onboardingSelectedLanguageID
            let memory = self.memoryBytes
            _ = await VoiceEngineLanguageCatalog.loadLegacyAppleLocaleIDs()
            guard !Task.isCancelled else { return }
            self.content = SpeechModelPickerContent(
                languageID: language,
                memoryBytes: memory,
                activeModel: active,
                customConfigured: self.customConfigured
            )
        }
        .task(id: self.selectedModel) {
            let model = self.selectedModel
            guard self.choices[model] == nil else { return }
            let choices = await VoiceEngineLanguageCatalog.dictationChoices(for: model)
            guard !Task.isCancelled else { return }
            self.choices[model] = choices
        }
    }

    private var memoryText: String? {
        ModelPickerFormat.memory(self.memoryBytes)
    }

    @ViewBuilder
    private func languageRow(_ model: SettingsStore.SpeechModel) -> some View {
        if self.language == .automatic, self.content != nil {
            let supported = VoiceEngineLanguageCatalog.languages(supportedBy: model)
            FluidFactRow(label: "Dictation language", value: supported.count == 1 ? supported[0].displayName : "Detected automatically")
            if let first = supported.first, supported.count > 1 {
                ModelPickerLanguagesRow(yourLanguage: first.displayName, supportsYourLanguage: true, otherLanguages: supported.dropFirst().map(\.displayName).sorted())
            }
        } else if self.language != .automatic {
            let options = self.choices[model] ?? []
            FluidFactRow(label: "Dictation language") {
                FluidDropdownPicker("Dictation language", selectedTitle: self.language.title, selection: Binding(
                    get: { self.language },
                    set: { self.drafts[model] = $0 }
                )) {
                    ForEach(options) { Text($0.title).tag($0) }
                }
                .fluidDropdownStyle()
                .disabled(options.isEmpty || self.viewModel.areSpeechModelActionsBlocked)
            }
        }
    }

    @ViewBuilder
    private func detail(_ model: SettingsStore.SpeechModel) -> some View {
        if model == .customOpenAI {
            self.customServiceDetail(model)
        } else {
            self.standardDetail(model)
        }
    }

    /// The custom service configures itself here: address, API key, model name, the live
    /// preview toggle, and a connection test. Nothing is downloaded; the service detects
    /// the language of each recording, so no language row appears.
    @ViewBuilder
    private func customServiceDetail(_ model: SettingsStore.SpeechModel) -> some View {
        ModelPickerDetailHeader(
            title: model.humanReadableName,
            logo: .speech(model),
            summary: model.cardDescription
        )
        CustomSpeechServiceSettingsForm(theme: self.theme)
    }

    @ViewBuilder
    private func standardDetail(_ model: SettingsStore.SpeechModel) -> some View {
        let isRecommended = model == self.content?.recommended
        ModelPickerDetailHeader(
            title: model.humanReadableName,
            logo: .speech(model),
            summary: isRecommended ? self.recommendationReason : model.cardDescription
        )
        self.languageRow(model)
        FluidFactRow(label: "Words while you talk", value: model.supportsStreaming ? "Yes" : "No, they appear when you stop")
        if let metal = self.viewModel.availableFastMode(for: model) {
            let downloaded = self.viewModel.installations.value.result.fastModeInstalledIDs.contains(model.id)
            let download = ByteCountFormatter.string(fromByteCount: metal.expectedDownloadBytes, countStyle: .file)
            FluidFactRow(label: "Fast mode") {
                Toggle("Fast mode", isOn: Binding(
                    get: { self.viewModel.installations.usesFastMode(for: model) },
                    set: { enabled in
                        if enabled {
                            self.fastModeOffer = self.viewModel.fastModeOffer(for: model)
                        } else {
                            self.viewModel.turnOffFastMode(for: model)
                        }
                    }
                ))
                .fluidSettingsSwitch()
                .disabled(self.viewModel.areSpeechModelActionsBlocked)
                .accessibilityHint(Self.fastModeNote)
            }
            .help(downloaded ? "Uses the files on this Mac." : "Downloads \(download) the first time.")
            Text(Self.fastModeNote)
                .fluidText(.label)
                .foregroundStyle(self.theme.look.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, self.theme.metrics.spacing.sm)
        }
        if let minimum = DashboardModelRecommendationPolicy.minimumMemoryGB(for: model) {
            FluidFactRow(label: "Good for", value: "\(minimum) GB Macs and up")
        }
        FluidFactRow(label: "Size", value: self.sizeText(model))
        if self.viewModel.installations.canUseModelActions {
            let installed = self.viewModel.isSpeechModelInstalled(model)
            if installed && model.canRemoveDownloadedFiles {
                FluidFactRow(label: "Downloaded files") {
                    if self.viewModel.isSpeechModelUpdateAvailable(model) {
                        Button("Update") { self.viewModel.downloadSpeechModel(model, updateWeights: true) }.fluidAction()
                    }
                    Button("Remove…") { self.removalTarget = model }.fluidAction()
                }
                .disabled(self.viewModel.areSpeechModelActionsBlocked)
            } else if !installed, model.cohereV2Descriptor?.hasPinnedArchive != false {
                FluidFactRow(label: "Keep current model") {
                    Button("Download only") { self.viewModel.downloadSpeechModel(model) }.fluidAction()
                }
                .disabled(self.viewModel.areSpeechModelActionsBlocked)
            }
        }
        if let source = model.externalCoreMLSpec?.sourceURL {
            Link("Model source", destination: source).fluidAction()
        }
    }

    private static let fastModeNote = "Up to \(CohereFastModeCopy.speedup) faster. Uses more battery."

    /// The header already shows this Mac's memory, so the reason does not repeat it.
    private var recommendationReason: String {
        guard let id = self.content?.languageID else { return "" }
        return "Recommended because it works with \(VoiceEngineLanguageCatalog.displayName(forLanguageID: id)) and fits your Mac."
    }

    private func sizeText(_ model: SettingsStore.SpeechModel) -> String {
        self.viewModel.speechModelDownloadSize(model)
            .replacingOccurrences(of: "~", with: "")
            .replacingOccurrences(of: "-", with: " ")
    }

    private var downloadStatus: String {
        switch self.viewModel.downloadStep {
        case .starting: "Starting download…"
        case let .downloading(percent): percent.map { "Downloading… \($0)%" } ?? "Downloading…"
        case let .settingUp(percent): percent.map { "Setting up… \($0)%" } ?? "Setting up… This can take a minute."
        case .cancelling: "Cancelling…"
        }
    }

    @ViewBuilder
    private func footer(_ model: SettingsStore.SpeechModel) -> some View {
        if model == .customOpenAI {
            self.customServiceFooter(model)
        } else {
            self.standardFooter(model)
        }
    }

    /// The service is configured before it reaches the list (through the configuration
    /// dialog), so the footer only activates it or closes. There is nothing to download,
    /// so no download states appear.
    @ViewBuilder
    private func customServiceFooter(_ model: SettingsStore.SpeechModel) -> some View {
        let active = model == self.settings.selectedSpeechModel
        if active && !self.viewModel.isPreparingSelectedModel && self.viewModel.asr.isAsrReady {
            Spacer(minLength: 0)
            Button("Done", action: self.close)
                .fluidAction(.primary, size: .large)
                .keyboardShortcut(.cancelAction)
        } else {
            if self.viewModel.areSpeechModelActionsBlocked {
                Text("Another model is busy. Try again in a moment.")
                    .fluidText(.label)
                    .foregroundStyle(self.theme.look.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button("Cancel", action: self.close)
                .fluidAction(size: .large)
                .keyboardShortcut(.cancelAction)
            Button("Use this model") {
                self.viewModel.activateSpeechModel(model, language: .automatic)
                self.close()
            }
            .fluidAction(.primary, size: .large)
            .keyboardShortcut(.defaultAction)
            .disabled(self.viewModel.areSpeechModelActionsBlocked)
        }
    }

    @ViewBuilder
    private func standardFooter(_ model: SettingsStore.SpeechModel) -> some View {
        let active = model == self.settings.selectedSpeechModel
        let installed = self.viewModel.isSpeechModelInstalled(model)
        let sameLanguage = self.language == VoiceEngineLanguageCatalog.binding(for: model, settings: self.settings)
        if self.viewModel.downloadingModel == model {
            Text(self.downloadStatus)
                .fluidText(.label)
                .foregroundStyle(self.theme.look.secondaryText)
                .fluidMonospacedDigit()
            Spacer(minLength: 0)
            Button("Cancel download", action: self.viewModel.cancelSpeechModelDownload)
                .fluidAction(size: .large)
                .disabled(self.viewModel.isCancellingModelDownload)
        } else if self.viewModel.asr.deletingModelID == model.id {
            Text("Removing files…").fluidText(.label)
        } else if active && self.viewModel.isPreparingSelectedModel {
            Text(self.viewModel.asr.modelPreparationStatusText).fluidText(.label)
            Spacer()
            Button("Cancel preparation", action: self.viewModel.cancelActiveModelPreparation)
                .fluidAction(size: .large)
                .disabled(self.viewModel.asr.isCancellingModelPreparation)
        } else if !self.viewModel.installations.canUseModelActions {
            Text(self.viewModel.installations.isChecking ? "Checking downloads…" : "Couldn’t check downloaded models.").fluidText(.label)
            Spacer()
            if !self.viewModel.installations.isChecking {
                Button("Retry check") { self.viewModel.installations.refresh() }.fluidAction(size: .large)
            }
        } else if model.cohereV2Descriptor?.hasPinnedArchive == false, !installed {
            Text("This model needs to be installed locally.")
                .fluidText(.label)
                .foregroundStyle(self.theme.look.secondaryText)
            Spacer(minLength: 0)
            Button("Done", action: self.close)
                .fluidAction(size: .large)
                .keyboardShortcut(.cancelAction)
        } else if active && installed && sameLanguage && self.viewModel.asr.isAsrReady {
            Spacer(minLength: 0)
            Button("Done", action: self.close)
                .fluidAction(.primary, size: .large)
                .keyboardShortcut(.cancelAction)
        } else {
            if self.viewModel.areSpeechModelActionsBlocked {
                Text("Another model is busy. Try again in a moment.")
                    .fluidText(.label)
                    .foregroundStyle(self.theme.look.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button("Cancel", action: self.close)
                .fluidAction(size: .large)
                .keyboardShortcut(.cancelAction)
            Button(installed ? (active && !sameLanguage ? "Apply language" : "Use this model") : "Download and use") {
                if installed {
                    self.viewModel.activateSpeechModel(model, language: self.language)
                    self.close()
                } else if self.viewModel.installations.usesFastMode(for: model) {
                    self.fastModeOffer = self.viewModel.fastModeOffer(for: model)
                } else {
                    self.viewModel.downloadAndActivateSpeechModel(model, language: self.language)
                }
            }
            .fluidAction(.primary, size: .large)
            .keyboardShortcut(.defaultAction)
            .disabled(self.viewModel.areSpeechModelActionsBlocked)
        }
    }
}

extension View {
    func cohereFastModeConfirmation(
        _ offer: Binding<CohereFastModeOffer?>,
        cancel: @escaping () -> Void = {},
        activate: @escaping (CohereFastModeOffer) -> Void
    ) -> some View {
        self.modifier(CohereFastModePresenter(offer: offer, cancel: cancel, activate: activate))
    }
}

private struct CohereFastModePresenter: ViewModifier {
    @Binding var offer: CohereFastModeOffer?
    let cancel: () -> Void
    let activate: (CohereFastModeOffer) -> Void
    @State private var accepted: CohereFastModeOffer?

    func body(content: Content) -> some View {
        content.sheet(item: self.$offer, onDismiss: {
            guard let accepted = self.accepted else { return }
            self.accepted = nil
            self.activate(accepted)
        }) { current in
            CohereFastModeConfirmation(offer: current) {
                self.offer = nil
                self.cancel()
            } activate: {
                self.accepted = current
                self.offer = nil
            }
            .interactiveDismissDisabled()
        }
    }
}

private struct CohereFastModeConfirmation: View {
    @Environment(\.theme) private var theme
    let offer: CohereFastModeOffer
    let cancel: () -> Void
    let activate: () -> Void

    var body: some View {
        let spacing = self.theme.metrics.spacing
        VStack(alignment: .leading, spacing: spacing.xl) {
            VStack(alignment: .leading, spacing: 0) {
                ModelPickerDetailHeader(
                    title: "Turn on Fast mode?",
                    logo: .speech(self.offer.model),
                    summary: self.offer.benefit
                )
                FluidFactRow(label: "Battery use", value: "Higher · Best when plugged in")
                FluidFactRow(label: self.offer.bytes == nil ? "Model files" : "Extra download", value: self.offer.downloadSize)
                FluidHairline()
            }

            Text("To turn it off, open **Speech & AI**, click **Change** under **Speech model**, then select **\(self.offer.model.humanReadableName)**.")
                .fluidText(.body)
                .foregroundStyle(self.theme.look.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: spacing.sm) {
                Spacer(minLength: 0)
                Button("Cancel", action: self.cancel)
                    .fluidAction(size: .large)
                    .keyboardShortcut(.cancelAction)
                Button(self.offer.action, action: self.activate)
                    .fluidAction(.primary, size: .large)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(spacing.xxl)
        .frame(width: AppTheme.Look.confirmationWidth)
        .fixedSize(horizontal: false, vertical: true)
        .background(self.theme.look.sheet)
    }
}
