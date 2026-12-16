import Foundation

/// Transcription provider that sends recorded audio to a user-configured
/// OpenAI-compatible speech recognition service (one `POST .../v1/audio/transcriptions`
/// endpoint; no SSE or WebSocket). There are no local model weights, so nothing is
/// downloaded, cached, or run on the GPU.
final class OpenAICompatibleASRProvider: TranscriptionProvider {
    /// Keychain account id for the service API key; never stored in UserDefaults.
    static let keychainProviderID = "custom-openai-asr"

    let name: String

    private let session: URLSession
    private let previewTimeout: TimeInterval
    private let finalTimeout: TimeInterval

    init(
        name: String = "Custom Service",
        session: URLSession = .shared,
        previewTimeout: TimeInterval = 8,
        finalTimeout: TimeInterval = 60
    ) {
        self.name = name
        self.session = session
        self.previewTimeout = previewTimeout
        self.finalTimeout = finalTimeout
    }

    var isAvailable: Bool {
        true
    }

    /// Nothing to download or load: the provider is ready as soon as the user
    /// configured a service URL and API key (checked per request).
    var isReady: Bool {
        true
    }

    func prepare(progressHandler: ((ModelPreparationProgress) -> Void)?) async throws {}

    /// There is nothing to fetch: report the service as present so the preparation
    /// flow skips its download step instead of flashing a bogus download state.
    func modelsExistOnDisk() -> Bool {
        true
    }

    func transcribe(_ samples: [Float]) async throws -> ASRTranscriptionResult {
        try await self.run(samples, preview: false)
    }

    /// Live preview reuses the same one-shot HTTP request, with a short timeout.
    /// Cancellation of the enclosing Task cancels the in-flight request.
    func transcribeStreaming(_ samples: [Float]) async throws -> ASRTranscriptionResult {
        try await self.run(samples, preview: true)
    }

    func transcribeFinal(_ samples: [Float]) async throws -> ASRTranscriptionResult {
        try await self.run(samples, preview: false)
    }

    /// Sends a short silent probe so the settings screen can verify the URL,
    /// model name, and API key without dictating.
    func testConnection() async throws {
        let client = self.makeClient(preview: true)
        let silence = [Float](repeating: 0, count: OpenAICompatibleASRRequest.sampleRate / 2)
        _ = try await client.transcribe(silence, preview: true)
    }

    private func run(_ samples: [Float], preview: Bool) async throws -> ASRTranscriptionResult {
        let client = self.makeClient(preview: preview)
        let text = try await client.transcribe(samples, preview: preview)
        return ASRTranscriptionResult(text: text)
    }

    private func makeClient(preview: Bool) -> OpenAICompatibleASRClient {
        let settings = SettingsStore.shared
        return OpenAICompatibleASRClient(
            baseURL: settings.customOpenAIASRBaseURL ?? "",
            modelName: settings.customOpenAIASRModelName,
            apiKey: try? settings.customOpenAIASRAPIKey,
            session: self.session,
            previewTimeout: self.previewTimeout,
            finalTimeout: self.finalTimeout
        )
    }
}
