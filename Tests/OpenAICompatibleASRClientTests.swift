import Foundation

// MARK: - Mock transport

/// Captures every request so the tests can assert headers and bodies without
/// touching the network. The handler decides the response or the thrown error.
private final class MockURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var storedHandler: ((URLRequest) throws -> (Data, URLResponse))?
    private static var storedRequests: [URLRequest] = []

    static func setHandler(_ handler: @escaping (URLRequest) throws -> (Data, URLResponse)) {
        lock.lock()
        storedHandler = handler
        storedRequests = []
        lock.unlock()
    }

    static func reset() {
        lock.lock()
        storedHandler = nil
        storedRequests = []
        lock.unlock()
    }

    static var requests: [URLRequest] {
        lock.lock()
        let snapshot = storedRequests
        lock.unlock()
        return snapshot
    }

    override static func canInit(with request: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Self.lock.lock()
        let handler = Self.storedHandler
        Self.storedRequests.append(self.request)
        Self.lock.unlock()
        guard let handler else {
            self.client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (data, response) = try handler(self.request)
            self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            self.client?.urlProtocol(self, didLoad: data)
            self.client?.urlProtocolDidFinishLoading(self)
        } catch {
            self.client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

// MARK: - Helpers

private func makeClient(
    baseURL: String = "https://api.example.com",
    modelName: String = "whisper-1",
    apiKey: String? = "test-key"
) -> OpenAICompatibleASRClient {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [MockURLProtocol.self]
    let session = URLSession(configuration: configuration)
    return OpenAICompatibleASRClient(
        baseURL: baseURL,
        modelName: modelName,
        apiKey: apiKey,
        session: session
    )
}

private func normalizeURL(_ baseURL: String) -> URL {
    do {
        return try OpenAICompatibleASRRequest.normalizedEndpointURL(baseURL: baseURL)
    } catch {
        preconditionFailure("expected a URL for \"\(baseURL)\", got \(error)")
    }
}

private func endpointResponse(_ request: URLRequest, statusCode: Int) -> URLResponse {
    guard let url = request.url else {
        preconditionFailure("mock request has no URL")
    }
    guard let response = HTTPURLResponse(
        url: url,
        statusCode: statusCode,
        httpVersion: "HTTP/1.1",
        headerFields: ["Content-Type": "application/json"]
    ) else {
        preconditionFailure("could not build the mock response")
    }
    return response
}

private func jsonResponse(_ request: URLRequest, _ text: String, statusCode: Int = 200) -> (Data, URLResponse) {
    let data = Data("{\"text\": \"\(text)\"}".utf8)
    return (data, endpointResponse(request, statusCode: statusCode))
}

private func rawResponse(_ request: URLRequest, _ data: Data, statusCode: Int = 200) -> (Data, URLResponse) {
    return (data, endpointResponse(request, statusCode: statusCode))
}

private func expectError(_ expected: OpenAICompatibleASRError, _ block: () async throws -> Any) async {
    do {
        _ = try await block()
        preconditionFailure("expected \(expected) but no error was thrown")
    } catch let error as OpenAICompatibleASRError {
        precondition(error == expected, "expected \(expected), got \(error)")
    } catch {
        preconditionFailure("expected \(expected), got \(error)")
    }
}

private func expectCancellation(_ block: () async throws -> Any) async {
    do {
        _ = try await block()
        preconditionFailure("expected cancellation but the request completed")
    } catch is CancellationError {
        // Expected.
    } catch let error as URLError {
        precondition(
            error.code == .cancelled || error.code == .timedOut,
            "expected cancellation, got \(error.code)"
        )
    } catch {
        preconditionFailure("expected cancellation, got \(error)")
    }
}

private func readUInt16(_ data: Data, _ offset: Int) -> UInt16 {
    let start = data.startIndex + offset
    return UInt16(data[start]) | UInt16(data[start + 1]) << 8
}

private func readInt16(_ data: Data, _ offset: Int) -> Int16 {
    Int16(bitPattern: readUInt16(data, offset))
}

private func readUInt32(_ data: Data, _ offset: Int) -> UInt32 {
    let start = data.startIndex + offset
    return UInt32(data[start])
        | UInt32(data[start + 1]) << 8
        | UInt32(data[start + 2]) << 16
        | UInt32(data[start + 3]) << 24
}

private func stringAt(_ data: Data, _ offset: Int, _ length: Int) -> String? {
    let start = data.startIndex + offset
    guard start + length <= data.endIndex else { return nil }
    return String(data: data.subdata(in: start..<start + length), encoding: .utf8)
}

/// Multipart bodies embed binary WAV bytes, so the tests check their ASCII
/// structure only; non-ASCII bytes are dropped.
private func asciiText(_ data: Data) -> String {
    var text = ""
    text.reserveCapacity(data.count)
    for byte in data {
        guard byte < 0x80, let scalar = UnicodeScalar(UInt32(byte)) else { continue }
        text.append(Character(scalar))
    }
    return text
}

/// Requests passing through a URLProtocol carry their body in `httpBodyStream`,
/// not `httpBody`; read whichever one is present.
private func requestBody(_ request: URLRequest) -> Data? {
    if let body = request.httpBody {
        return body
    }
    guard let stream = request.httpBodyStream else {
        return nil
    }
    stream.open()
    defer { stream.close() }
    var data = Data()
    let bufferSize = 16_384
    let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
    defer { buffer.deallocate() }
    while stream.hasBytesAvailable {
        let read = stream.read(buffer, maxLength: bufferSize)
        guard read > 0 else { break }
        data.append(buffer, count: read)
    }
    return data
}

// MARK: - Tests

@main
enum OpenAICompatibleASRClientTests {
    static func main() async throws {
        await testURLNormalization()
        testWAVEncoding()
        testSegmentation()
        testMultipartBody()
        try await testRequestShape()
        try await testTranscriptionResults()
        try await testErrorBranches()
        try await testTimeoutMapping()
        try await testCancellation()
        testResponseParsing()
        MockURLProtocol.reset()
        print("PASS: OpenAI-compatible ASR client tests")
    }

    static func testURLNormalization() async {
        let root = normalizeURL("https://api.example.com")
        precondition(root.absoluteString == "https://api.example.com/v1/audio/transcriptions", root.absoluteString)

        let versioned = normalizeURL("https://api.example.com/v1")
        precondition(versioned.absoluteString == "https://api.example.com/v1/audio/transcriptions", versioned.absoluteString)

        let audioRoot = normalizeURL("https://api.example.com/v1/audio")
        precondition(audioRoot.absoluteString == "https://api.example.com/v1/audio/transcriptions", audioRoot.absoluteString)

        let complete = normalizeURL("https://api.example.com/v1/audio/transcriptions")
        precondition(complete.absoluteString == "https://api.example.com/v1/audio/transcriptions", complete.absoluteString)

        let prefixed = normalizeURL("https://api.example.com/gateway/stt")
        precondition(
            prefixed.absoluteString == "https://api.example.com/gateway/stt/audio/transcriptions",
            prefixed.absoluteString
        )

        let slashed = normalizeURL("https://api.example.com///")
        precondition(slashed.absoluteString == "https://api.example.com/v1/audio/transcriptions", slashed.absoluteString)

        let padded = normalizeURL("  https://api.example.com/v1  ")
        precondition(padded.absoluteString == "https://api.example.com/v1/audio/transcriptions", padded.absoluteString)

        let local = normalizeURL("http://localhost:8080")
        precondition(local.absoluteString == "http://localhost:8080/v1/audio/transcriptions", local.absoluteString)

        await expectError(.missingBaseURL) {
            try OpenAICompatibleASRRequest.normalizedEndpointURL(baseURL: "")
        }
        await expectError(.missingBaseURL) {
            try OpenAICompatibleASRRequest.normalizedEndpointURL(baseURL: "   ")
        }
        await expectError(.invalidBaseURL("not a url")) {
            try OpenAICompatibleASRRequest.normalizedEndpointURL(baseURL: "not a url")
        }
        await expectError(.invalidBaseURL("ftp://api.example.com")) {
            try OpenAICompatibleASRRequest.normalizedEndpointURL(baseURL: "ftp://api.example.com")
        }
        await expectError(.invalidBaseURL("https://")) {
            try OpenAICompatibleASRRequest.normalizedEndpointURL(baseURL: "https://")
        }
        print("PASS: URL normalization")
    }

    static func testWAVEncoding() {
        let samples: [Float] = [0.0, 0.5, -0.5, 1.0, -1.0, 2.0, -3.0, 0.25]
        let data = OpenAICompatibleASRRequest.wavData(from: samples)
        precondition(data.count == 44 + samples.count * 2, "\(data.count)")
        precondition(stringAt(data, 0, 4) == "RIFF")
        precondition(readUInt32(data, 4) == UInt32(36 + samples.count * 2))
        precondition(stringAt(data, 8, 4) == "WAVE")
        precondition(stringAt(data, 12, 4) == "fmt ")
        precondition(readUInt32(data, 16) == 16)
        precondition(readUInt16(data, 20) == 1) // PCM
        precondition(readUInt16(data, 22) == 1) // mono
        precondition(readUInt32(data, 24) == 16_000) // sample rate
        precondition(readUInt32(data, 28) == 32_000) // byte rate
        precondition(readUInt16(data, 32) == 2) // block align
        precondition(readUInt16(data, 34) == 16) // bits per sample
        precondition(stringAt(data, 36, 4) == "data")
        precondition(readUInt32(data, 40) == UInt32(samples.count * 2))

        // Clamped to [-1, 1] and rounded, little-endian 16-bit samples.
        let expected: [Int16] = [0, 16_384, -16_384, 32_767, -32_767, 32_767, -32_767, 8_192]
        for (index, value) in expected.enumerated() {
            precondition(
                readInt16(data, 44 + index * 2) == value,
                "sample \(index): \(readInt16(data, 44 + index * 2)) != \(value)"
            )
        }

        let pcm = Data([1, 0, 2, 0])
        let wrapped = OpenAICompatibleASRRequest.wavData(pcmData: pcm)
        precondition(wrapped.count == 48)
        precondition(readUInt32(wrapped, 40) == 4)
        precondition(wrapped.suffix(4) == pcm)
        print("PASS: WAV encoding")
    }

    static func testSegmentation() {
        let maximum = OpenAICompatibleASRRequest.maximumSamplesPerRequest
        precondition(maximum == (26_214_400 - 44 - 512) / 2)

        precondition(OpenAICompatibleASRRequest.segments(for: []).count == 1)
        precondition(OpenAICompatibleASRRequest.segments(for: [0.1, 0.2]).count == 1)

        let exactlyMaximum = [Float](repeating: 0, count: maximum)
        precondition(OpenAICompatibleASRRequest.segments(for: exactlyMaximum).count == 1)
        precondition(
            OpenAICompatibleASRRequest.wavData(from: exactlyMaximum).count
                <= OpenAICompatibleASRRequest.maximumUploadBytes
        )

        let oversize = [Float](repeating: 0, count: maximum * 2 + 10)
        let segments = OpenAICompatibleASRRequest.segments(for: oversize)
        precondition(segments.count == 3, "\(segments.count)")
        precondition(segments[0].count == maximum)
        precondition(segments[1].count == maximum)
        precondition(segments[2].count == 10)
        precondition(segments.reduce(0) { $0 + $1.count } == oversize.count)
        for segment in segments {
            precondition(
                OpenAICompatibleASRRequest.wavData(from: segment).count
                    <= OpenAICompatibleASRRequest.maximumUploadBytes
            )
        }
        print("PASS: segmentation")
    }

    static func testMultipartBody() {
        let audio = Data([1, 2, 3, 4])
        let body = OpenAICompatibleASRRequest.multipartBody(
            audio: audio,
            modelName: "whisper-1",
            boundary: "TESTBOUNDARY"
        )
        let text = asciiText(body)
        precondition(text.hasPrefix("--TESTBOUNDARY\r\n"))
        precondition(text.hasSuffix("--TESTBOUNDARY--\r\n"))
        precondition(text.contains("Content-Disposition: form-data; name=\"file\"; filename=\"audio.wav\""))
        precondition(text.contains("Content-Type: audio/wav"))
        precondition(text.contains("name=\"model\"\r\n\r\nwhisper-1\r\n"))
        precondition(text.contains("name=\"response_format\"\r\n\r\njson\r\n"))
        precondition(!text.contains("name=\"language\""), "must not pin a language: auto-detect only")
        precondition(text.contains(asciiText(audio)))

        let blankModel = OpenAICompatibleASRRequest.multipartBody(
            audio: audio,
            modelName: "   ",
            boundary: "B"
        )
        precondition(!asciiText(blankModel).contains("name=\"model\""))
        print("PASS: multipart body")
    }

    static func testRequestShape() async throws {
        MockURLProtocol.setHandler { request in jsonResponse(request, "hello") }
        let client = makeClient()
        _ = try await client.transcribe([0.1, -0.2], preview: false)

        let requests = MockURLProtocol.requests
        precondition(requests.count == 1, "\(requests.count)")
        let request = requests[0]
        precondition(request.httpMethod == "POST")
        precondition(request.url?.absoluteString == "https://api.example.com/v1/audio/transcriptions")
        precondition(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-key")
        let contentType = request.value(forHTTPHeaderField: "Content-Type") ?? ""
        precondition(contentType.hasPrefix("multipart/form-data; boundary=FluidVoice-"), contentType)
        guard let httpBody = requestBody(request) else {
            preconditionFailure("request has no body")
        }
        let boundary = contentType.replacingOccurrences(of: "multipart/form-data; boundary=", with: "")
        let bodyText = asciiText(httpBody)
        precondition(bodyText.contains("--\(boundary)\r\n"))
        precondition(bodyText.contains("filename=\"audio.wav\""))
        precondition(bodyText.contains("name=\"model\"\r\n\r\nwhisper-1\r\n"))
        precondition(bodyText.contains("name=\"response_format\"\r\n\r\njson\r\n"))
        precondition(!bodyText.contains("name=\"language\""))
        print("PASS: request shape")
    }

    static func testTranscriptionResults() async throws {
        MockURLProtocol.setHandler { request in jsonResponse(request, "你好 world") }
        let client = makeClient()
        let text = try await client.transcribe([0.1], preview: false)
        precondition(text == "你好 world", text)

        MockURLProtocol.setHandler { request in jsonResponse(request, "") }
        let empty = try await client.transcribe([0.1], preview: false)
        precondition(empty.isEmpty)

        // Empty audio never reaches the network.
        MockURLProtocol.setHandler { request in jsonResponse(request, "unused") }
        let noSamples = try await client.transcribe([], preview: false)
        precondition(noSamples.isEmpty)
        precondition(MockURLProtocol.requests.isEmpty)

        // A blank API key is refused before any request.
        let noKey = makeClient(apiKey: "   ")
        await expectError(.missingAPIKey) {
            try await noKey.transcribe([0.1], preview: false)
        }
        precondition(MockURLProtocol.requests.isEmpty)
        print("PASS: transcription results")
    }

    static func testErrorBranches() async throws {
        let client = makeClient()

        await expectError(.missingBaseURL) {
            try await makeClient(baseURL: "").transcribe([0.1], preview: false)
        }
        await expectError(.missingAPIKey) {
            try await makeClient(apiKey: nil).transcribe([0.1], preview: false)
        }

        MockURLProtocol.setHandler { request in rawResponse(request, Data(), statusCode: 401) }
        await expectError(.unauthorized) {
            try await client.transcribe([0.1], preview: false)
        }

        MockURLProtocol.setHandler { request in rawResponse(request, Data(), statusCode: 403) }
        await expectError(.unauthorized) {
            try await client.transcribe([0.1], preview: false)
        }

        MockURLProtocol.setHandler { request in rawResponse(request, Data(), statusCode: 413) }
        await expectError(.payloadTooLarge) {
            try await client.transcribe([0.1], preview: false)
        }

        MockURLProtocol.setHandler { request in
            rawResponse(request, Data("{\"error\":{\"message\":\"quota exceeded\"}}".utf8), statusCode: 500)
        }
        await expectError(.serverRejected("quota exceeded")) {
            try await client.transcribe([0.1], preview: false)
        }

        MockURLProtocol.setHandler { request in rawResponse(request, Data("boom".utf8), statusCode: 500) }
        await expectError(.serverRejected("HTTP 500")) {
            try await client.transcribe([0.1], preview: false)
        }

        MockURLProtocol.setHandler { request in rawResponse(request, Data("{\"nope\":1}".utf8)) }
        await expectError(.malformedResponse("{\"nope\":1}")) {
            try await client.transcribe([0.1], preview: false)
        }

        MockURLProtocol.setHandler { _ in (Data(), URLResponse()) }
        await expectError(.malformedResponse("")) {
            try await client.transcribe([0.1], preview: false)
        }
        print("PASS: error branches")
    }

    static func testTimeoutMapping() async throws {
        MockURLProtocol.setHandler { _ throws -> (Data, URLResponse) in
            throw URLError(.timedOut)
        }
        let client = makeClient()
        await expectError(.requestTimedOut) {
            try await client.transcribe([0.1], preview: true)
        }
        print("PASS: timeout mapping")
    }

    static func testCancellation() async throws {
        let gate = DispatchSemaphore(value: 0)
        MockURLProtocol.setHandler { request in
            gate.wait()
            return jsonResponse(request, "never")
        }
        let client = makeClient()
        let task = Task {
            try await client.transcribe([0.1], preview: false)
        }
        // Wait until the mock has the request in flight, then cancel.
        while MockURLProtocol.requests.isEmpty {
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        task.cancel()
        await expectCancellation {
            try await task.value
        }
        gate.signal()
        print("PASS: cancellation")
    }

    static func testResponseParsing() {
        precondition(OpenAICompatibleASRClient.transcribedText(from: Data("{\"text\":\"ok\"}".utf8)) == "ok")
        precondition(OpenAICompatibleASRClient.transcribedText(from: Data("{\"text\":\"\"}".utf8)) == "")
        precondition(OpenAICompatibleASRClient.transcribedText(from: Data("{\"other\":1}".utf8)) == nil)
        precondition(OpenAICompatibleASRClient.transcribedText(from: Data("not json".utf8)) == nil)
        precondition(
            OpenAICompatibleASRClient.errorMessage(from: Data("{\"error\":{\"message\":\"bad key\"}}".utf8))
                == "bad key"
        )
        precondition(OpenAICompatibleASRClient.errorMessage(from: Data("{\"error\":{}}".utf8)) == nil)
        precondition(OpenAICompatibleASRClient.errorMessage(from: Data("plain".utf8)) == nil)
        print("PASS: response parsing")
    }
}
