import SwiftUI

/// Configuration form for the custom OpenAI-compatible speech recognition service:
/// service URL, API key (Keychain only), model name, streaming-preview toggle,
/// and a connection test. Shown in the speech model pop-up's detail panel when the
/// custom model is selected, and in speech recognition settings.
struct CustomSpeechServiceSettingsForm: View {
    @ObservedObject private var settings = SettingsStore.shared
    let theme: AppTheme

    @State private var baseURLText = ""
    @State private var modelNameText = ""
    @State private var apiKeyText = ""
    @State private var isTestingConnection = false
    @State private var statusText: String?
    @State private var statusIsFailure = false

    private var secondaryText: Color {
        Color(nsColor: .secondaryLabelColor)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "network")
                    .font(self.theme.typography.bodySmall)
                    .foregroundStyle(self.theme.palette.accent)
                Text("Custom Speech Recognition Service")
                    .font(.fluidSystem(size: 14, weight: .semibold))
                    .foregroundStyle(self.theme.palette.primaryText)
                Spacer()
            }

            Text("Dictation audio is sent to this OpenAI-compatible service. Language is detected automatically (Chinese, English, Japanese, and mixed speech). Nothing is downloaded; the API key stays in the Keychain.")
                .font(self.theme.typography.bodySmall)
                .foregroundStyle(self.secondaryText)

            VStack(alignment: .leading, spacing: 4) {
                Text("Service URL")
                    .font(self.theme.typography.bodySmallStrong)
                    .foregroundStyle(self.secondaryText)
                TextField("https://api.example.com", text: self.$baseURLText)
                    .textFieldStyle(.roundedBorder)
                    .disableAutocorrection(true)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("API Key")
                    .font(self.theme.typography.bodySmallStrong)
                    .foregroundStyle(self.secondaryText)
                SecureField(
                    self.settings.hasCustomOpenAIASRAPIKey ? "Stored in the Keychain — press Return to replace" : "Enter the service API key",
                    text: self.$apiKeyText
                )
                .textFieldStyle(.roundedBorder)
                .disableAutocorrection(true)
                .onSubmit { self.saveAPIKey() }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Model Name (optional)")
                    .font(self.theme.typography.bodySmallStrong)
                    .foregroundStyle(self.secondaryText)
                TextField("whisper-1", text: self.$modelNameText)
                    .textFieldStyle(.roundedBorder)
                    .disableAutocorrection(true)
            }

            Toggle(isOn: Binding(
                get: { self.settings.customOpenAIASRStreamingPreviewEnabled },
                set: { self.settings.customOpenAIASRStreamingPreviewEnabled = $0 }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Show live preview while recording")
                        .font(self.theme.typography.bodySmallStrong)
                        .foregroundStyle(self.theme.palette.primaryText)
                    Text("Sends the recording so far to the service about once per second. Off means text appears when you stop.")
                        .font(self.theme.typography.bodySmall)
                        .foregroundStyle(self.secondaryText)
                }
            }

            HStack(spacing: 8) {
                Button("Save") {
                    self.saveService()
                }
                .fluidGlassAction(prominent: true)
                .controlSize(.small)

                Button("Test Connection") {
                    self.testConnection()
                }
                .fluidOutlinedButton()
                .controlSize(.small)
                .disabled(self.isTestingConnection || self.normalizedBaseURL.isEmpty)

                if self.isTestingConnection {
                    ProgressView().controlSize(.mini)
                }

                Spacer()
            }

            if let statusText {
                HStack(spacing: 6) {
                    Image(systemName: self.statusIsFailure ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(self.theme.typography.bodySmall)
                        .foregroundStyle(self.statusIsFailure ? .orange : Color.fluidGreen)
                    Text(statusText)
                        .font(self.theme.typography.bodySmall)
                        .foregroundStyle(self.statusIsFailure ? .orange : self.secondaryText)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(self.theme.palette.cardBackground.opacity(0.9))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(self.theme.palette.cardBorder.opacity(0.3), lineWidth: 1)
                )
        )
        .onAppear { self.loadFromSettings() }
    }

    private var normalizedBaseURL: String {
        self.baseURLText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func loadFromSettings() {
        self.baseURLText = self.settings.customOpenAIASRBaseURL ?? ""
        self.modelNameText = self.settings.customOpenAIASRModelName
        self.apiKeyText = self.settings.customOpenAIASRAPIKey ?? ""
    }

    private func saveService() {
        self.settings.customOpenAIASRBaseURL = self.normalizedBaseURL.isEmpty ? nil : self.normalizedBaseURL
        self.settings.customOpenAIASRModelName = self.modelNameText
        self.saveAPIKey()
        SpeechModelInstallationSnapshot.shared.refresh()
        self.statusText = "Service settings saved."
        self.statusIsFailure = false
    }

    private func saveAPIKey() {
        let trimmed = self.apiKeyText.trimmingCharacters(in: .whitespacesAndNewlines)
        self.settings.customOpenAIASRAPIKey = trimmed.isEmpty ? nil : trimmed
    }

    private func testConnection() {
        self.saveService()
        self.isTestingConnection = true
        self.statusText = nil
        Task {
            do {
                try await OpenAICompatibleASRProvider().testConnection()
                self.statusText = "Connection succeeded. The service accepted the request."
                self.statusIsFailure = false
            } catch {
                self.statusText = error.localizedDescription
                self.statusIsFailure = true
            }
            self.isTestingConnection = false
        }
    }
}

extension VoiceEngineSettingsView {
    /// The custom service configuration card, shown when the custom model is previewed.
    var customSpeechServiceSettingsCard: some View {
        CustomSpeechServiceSettingsForm(theme: self.theme)
    }
}
