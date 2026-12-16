import Foundation

// MARK: - Errors

/// Readable failures for requests to a user-configured OpenAI-compatible transcription service.
enum OpenAICompatibleASRError: LocalizedError, Equatable {
    case missingBaseURL
    case missingAPIKey
    case invalidBaseURL(String)
    case audioTooLarge
    case unauthorized
    case payloadTooLarge
    case serverRejected(String)
    case malformedResponse(String)
    case requestTimedOut

    var errorDescription: String? {
        switch self {
        case .missingBaseURL:
            return "The custom speech recognition service URL is not set."
        case .missingAPIKey:
            return "The API key for the custom speech recognition service is not set."
        case let .invalidBaseURL(value):
            return "The custom speech recognition service URL \"\(value)\" is not a valid http(s) address."
        case .audioTooLarge:
            return "The recording is too large for one request to the custom speech recognition service."
        case .unauthorized:
            return "The custom speech recognition service rejected the API key (401). Update the key in Settings."
        case .payloadTooLarge:
            return "The custom speech recognition service rejected the audio as too large (413)."
        case let .serverRejected(message):
            return "The custom speech recognition service returned an error: \(message)"
        case let .malformedResponse(body):
            return "The custom speech recognition service returned an unexpected response: \(body)"
        case .requestTimedOut:
            return "The custom speech recognition service did not respond in time."
        }
    }
}

// MARK: - Request Building

/// Pure helpers for turning 16 kHz mono PCM samples into an OpenAI-compatible
/// `POST /v1/audio/transcriptions` request. Kept free of app dependencies so the
/// unit tests compile this file on its own.
enum OpenAICompatibleASRRequest {
    /// Mirrors the service-side 25 MiB upload limit with margin for multipart fields.
    static let maximumUploadBytes = 26_214_400
    static let sampleRate = 16_000
    static let wavHeaderBytes = 44
    /// Room for the multipart fields, boundary lines, and HTTP header slack.
    static let multipartOverheadBytes = 512

    /// The largest sample count whose WAV payload fits under `maximumUploadBytes`.
    static var maximumSamplesPerRequest: Int {
        (maximumUploadBytes - wavHeaderBytes - multipartOverheadBytes) / 2
    }

    /// Normalizes a user-entered base URL into the full transcription endpoint.
    /// Accepts the root (`https://api.example.com`), a version prefix (`.../v1`),
    /// or the complete endpoint; any custom path prefix is preserved.
    static func normalizedEndpointURL(baseURL: String) throws -> URL {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw OpenAICompatibleASRError.missingBaseURL }
        guard var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty
        else { throw OpenAICompatibleASRError.invalidBaseURL(trimmed) }

        var path = components.path
        while path.hasSuffix("/") {
            path.removeLast()
        }
        if path.isEmpty {
            path = "/v1/audio/transcriptions"
        } else if path.hasSuffix("/transcriptions") {
            // Already a complete endpoint; keep any custom path prefix.
        } else if path.hasSuffix("/audio") {
            path += "/transcriptions"
        } else {
            path += "/audio/transcriptions"
        }
        components.path = path
        guard let url = components.url else { throw OpenAICompatibleASRError.invalidBaseURL(trimmed) }
        return url
    }

    /// Encodes 16 kHz mono samples as a 16-bit PCM WAV payload, clamping to [-1, 1].
    static func wavData(from samples: [Float]) -> Data {
        var pcm = Data(capacity: samples.count * 2)
        for sample in samples {
            let clamped = min(1.0, max(-1.0, sample))
            let value = Int16((clamped * 32_767).rounded())
            withUnsafeBytes(of: value.littleEndian) { pcm.append(contentsOf: $0) }
        }
        return self.wavData(pcmData: pcm)
    }

    /// Wraps raw little-endian PCM bytes in a canonical 44-byte WAV header.
    static func wavData(pcmData: Data) -> Data {
        var data = Data()
        data.append(contentsOf: Array("RIFF".utf8))
        data.append(self.littleEndian(UInt32(36 + pcmData.count)))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        data.append(self.littleEndian(UInt32(16)))
        data.append(self.littleEndian(UInt16(1))) // PCM
        data.append(self.littleEndian(UInt16(1))) // mono
        data.append(self.littleEndian(UInt32(UInt32(self.sampleRate))))
        data.append(self.littleEndian(UInt32(UInt32(self.sampleRate) * 2))) // byte rate
        data.append(self.littleEndian(UInt16(2))) // block align
        data.append(self.littleEndian(UInt16(16))) // bits per sample
        data.append(contentsOf: Array("data".utf8))
        data.append(self.littleEndian(UInt32(UInt32(pcmData.count))))
        data.append(pcmData)
        return data
    }

    /// Splits samples into upload-sized segments, each fitting under the size limit.
    static func segments(for samples: [Float]) -> [[Float]] {
        guard samples.count > self.maximumSamplesPerRequest else { return [samples] }
        var result: [[Float]] = []
        var start = 0
        while start < samples.count {
            let end = min(samples.count, start + Self.maximumSamplesPerRequest)
            result.append(Array(samples[start..<end]))
            start = end
        }
        return result
    }

    /// Builds the `multipart/form-data` body: the WAV file, the optional model name,
    /// and `response_format=json`. No `language` field is sent, so the service
    /// auto-detects Chinese, English, Japanese, and mixed speech.
    static func multipartBody(audio: Data, modelName: String, boundary: String) -> Data {
        var body = Data()
        func appendPart(header: String, payload: Data) {
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("\(header)\r\n\r\n".utf8))
            body.append(payload)
            body.append(Data("\r\n".utf8))
        }
        appendPart(
            header: "Content-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\nContent-Type: audio/wav",
            payload: audio
        )
        let trimmedModel = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedModel.isEmpty {
            appendPart(header: "Content-Disposition: form-data; name=\"model\"", payload: Data(trimmedModel.utf8))
        }
        appendPart(header: "Content-Disposition: form-data; name=\"response_format\"", payload: Data("json".utf8))
        body.append(Data("--\(boundary)--\r\n".utf8))
        return body
    }

    private static func littleEndian<T: FixedWidthInteger>(_ value: T) -> Data {
        Data(withUnsafeBytes(of: value.littleEndian) { Data($0) })
    }
}

// MARK: - HTTP Client

/// Sends recorded audio to a user-configured OpenAI-compatible transcription
/// service (`POST .../v1/audio/transcriptions`) and parses `{"text": "..."}`.
/// The session is injectable so tests never touch the network.
struct OpenAICompatibleASRClient {
    let baseURL: String
    let modelName: String
    let apiKey: String?
    let session: URLSession
    /// Live-preview requests fail fast; final transcription of long audio gets more.
    var previewTimeout: TimeInterval
    var finalTimeout: TimeInterval

    init(
        baseURL: String,
        modelName: String,
        apiKey: String?,
        session: URLSession = .shared,
        previewTimeout: TimeInterval = 8,
        finalTimeout: TimeInterval = 60
    ) {
        self.baseURL = baseURL
        self.modelName = modelName
        self.apiKey = apiKey
        self.session = session
        self.previewTimeout = previewTimeout
        self.finalTimeout = finalTimeout
    }

    /// Transcribes 16 kHz mono samples, splitting anything over the upload limit
    /// into sequential requests and joining the texts. Honors Task cancellation:
    /// an in-flight request cancels with the enclosing task.
    func transcribe(_ samples: [Float], preview: Bool) async throws -> String {
        let url = try OpenAICompatibleASRRequest.normalizedEndpointURL(baseURL: self.baseURL)
        guard let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            throw OpenAICompatibleASRError.missingAPIKey
        }
        guard !samples.isEmpty else { return "" }
        let segments = OpenAICompatibleASRRequest.segments(for: samples)
        var texts: [String] = []
        texts.reserveCapacity(segments.count)
        for segment in segments {
            try texts.append(await self.send(url, samples: segment, key: key, timeout: preview ? self.previewTimeout : self.finalTimeout))
        }
        return texts.joined(separator: " ")
    }

    private func send(_ url: URL, samples: [Float], key: String, timeout: TimeInterval) async throws -> String {
        let audio = OpenAICompatibleASRRequest.wavData(from: samples)
        guard audio.count <= OpenAICompatibleASRRequest.maximumUploadBytes else {
            throw OpenAICompatibleASRError.audioTooLarge
        }
        let boundary = "FluidVoice-\(UUID().uuidString)"
        let body = OpenAICompatibleASRRequest.multipartBody(audio: audio, modelName: self.modelName, boundary: boundary)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await self.session.data(for: request)
        } catch let error as URLError where error.code == .timedOut {
            throw OpenAICompatibleASRError.requestTimedOut
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw OpenAICompatibleASRError.malformedResponse(String(data: data, encoding: .utf8) ?? "<no body>")
        }
        switch httpResponse.statusCode {
        case 200...299:
            break
        case 401, 403:
            throw OpenAICompatibleASRError.unauthorized
        case 413:
            throw OpenAICompatibleASRError.payloadTooLarge
        default:
            throw OpenAICompatibleASRError.serverRejected(Self.errorMessage(from: data) ?? "HTTP \(httpResponse.statusCode)")
        }
        guard let text = Self.transcribedText(from: data) else {
            let snippet = String(data: data.prefix(200), encoding: .utf8) ?? "<no body>"
            throw OpenAICompatibleASRError.malformedResponse(snippet)
        }
        return text
    }

    /// Extracts the OpenAI-format error message from `{"error": {"message": "..."}}`.
    static func errorMessage(from data: Data) -> String? {
        guard
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let error = json["error"] as? [String: Any]
        else { return nil }
        if let message = error["message"] as? String, !message.isEmpty { return message }
        return nil
    }

    /// Parses `{"text": "..."}`; empty text is a valid empty transcription.
    static func transcribedText(from data: Data) -> String? {
        guard
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let text = json["text"] as? String
        else { return nil }
        return text
    }
}
