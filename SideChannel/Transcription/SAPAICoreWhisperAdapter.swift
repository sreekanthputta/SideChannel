import Foundation

final class SAPAICoreWhisperAdapter: SpeechAdapter {
    let name = "SAP AI Core"
    private let credentials: SAPCredentials
    private var tokenCache: TokenCache
    private var cachedDeploymentId: String?

    init(credentialsJson: String) throws {
        credentials = try JSONDecoder().decode(SAPCredentials.self, from: Data(credentialsJson.utf8))
        tokenCache = TokenCache()
    }

    func warmup() async {
        _ = try? await getToken()
        _ = try? await getDeploymentId()
    }

    func transcribe(audioData: Data, language: String? = nil) async throws -> [TranscribedSegment] {
        guard !audioData.isEmpty else { return [] }

        let token = try await getToken()
        let deploymentId = try await getDeploymentId()

        let boundary = UUID().uuidString
        var body = Data()
        body.appendMultipart(boundary: boundary, name: "file", filename: "audio.wav", contentType: "audio/wav", data: audioData)
        body.appendMultipart(boundary: boundary, name: "model", value: "whisper")
        body.appendMultipart(boundary: boundary, name: "response_format", value: "verbose_json")
        body.appendMultipart(boundary: boundary, name: "timestamp_granularities[]", value: "segment")
        if let language { body.appendMultipart(boundary: boundary, name: "language", value: language) }
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)

        let url = URL(string: "\(credentials.serviceurls.AI_API_URL)/v2/inference/deployments/\(deploymentId)/audio/transcriptions?api-version=2024-02-01")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("default", forHTTPHeaderField: "AI-Resource-Group")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw SpeechAdapterError.apiError(status, String(data: data, encoding: .utf8) ?? "")
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }

        if let segments = json["segments"] as? [[String: Any]] {
            return segments.compactMap { seg in
                guard let text = seg["text"] as? String,
                      let start = seg["start"] as? Double,
                      let end = seg["end"] as? Double else { return nil }
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                return TranscribedSegment(text: trimmed, startOffset: start, endOffset: end)
            }
        }

        if let text = json["text"] as? String, !text.isEmpty {
            return [TranscribedSegment(text: text.trimmingCharacters(in: .whitespacesAndNewlines), startOffset: 0, endOffset: 0)]
        }
        return []
    }

    private func getToken() async throws -> String {
        if let cached = tokenCache.token, Date() < tokenCache.expiry {
            return cached
        }

        let url = URL(string: "\(credentials.url)/oauth/token?grant_type=client_credentials")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let basic = Data("\(credentials.clientid):\(credentials.clientsecret)".utf8).base64EncodedString()
        request.setValue("Basic \(basic)", forHTTPHeaderField: "Authorization")

        let (data, _) = try await retry { try await URLSession.shared.data(for: request) }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = json["access_token"] as? String else {
            throw SpeechAdapterError.authFailed("Invalid token response")
        }

        let expiry = Date().addingTimeInterval((json["expires_in"] as? Double ?? 43200) - 60)
        tokenCache = TokenCache(token: token, expiry: expiry)
        return token
    }

    private func getDeploymentId() async throws -> String {
        if let cached = cachedDeploymentId { return cached }

        let token = try await getToken()
        let url = URL(string: "\(credentials.serviceurls.AI_API_URL)/v2/lm/deployments?scenarioId=foundation-models&status=RUNNING")!
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("default", forHTTPHeaderField: "AI-Resource-Group")

        let (data, _) = try await retry { try await URLSession.shared.data(for: request) }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let resources = json["resources"] as? [[String: Any]] else {
            throw SpeechAdapterError.authFailed("Invalid deployments response")
        }

        for dep in resources {
            guard let id = dep["id"] as? String else { continue }
            if let configName = dep["configurationName"] as? String,
               configName.localizedCaseInsensitiveContains("whisper") {
                cachedDeploymentId = id
                return id
            }
        }
        throw SpeechAdapterError.authFailed("No 'whisper' deployment found")
    }

    private func retry<T>(maxAttempts: Int = 3, _ block: () async throws -> T) async throws -> T {
        var lastError: Error?
        for attempt in 1...maxAttempts {
            do {
                return try await block()
            } catch {
                lastError = error
                Log.error("SAP AI Core Whisper retry \(attempt)/\(maxAttempts): \(error.localizedDescription)")
                if attempt < maxAttempts {
                    try? await Task.sleep(for: .seconds(Double(attempt)))
                }
            }
        }
        throw lastError!
    }
}

struct SAPCredentials: Codable, Sendable {
    let serviceurls: ServiceURLs
    let clientid: String
    let clientsecret: String
    let url: String

    struct ServiceURLs: Codable, Sendable {
        let AI_API_URL: String
    }
}

struct TokenCache: Sendable {
    var token: String?
    var expiry: Date = .distantPast

    init(token: String? = nil, expiry: Date = .distantPast) {
        self.token = token
        self.expiry = expiry
    }
}
