import Foundation

struct GroqWhisperAdapter: SpeechAdapter {
    let name = "Groq"
    private let apiKey: String
    private let model: String
    private let url = URL(string: "https://api.groq.com/openai/v1/audio/transcriptions")!

    init(apiKey: String, model: String = "whisper-large-v3-turbo") {
        self.apiKey = apiKey
        self.model = model
    }

    func transcribe(audioData: Data, language: String? = nil) async throws -> [TranscribedSegment] {
        guard !audioData.isEmpty else { return [] }
        guard !apiKey.isEmpty else { throw SpeechAdapterError.noCredentials }

        let boundary = UUID().uuidString
        var body = Data()
        body.appendMultipart(boundary: boundary, name: "file", filename: "audio.wav", contentType: "audio/wav", data: audioData)
        body.appendMultipart(boundary: boundary, name: "model", value: model)
        body.appendMultipart(boundary: boundary, name: "response_format", value: "verbose_json")
        body.appendMultipart(boundary: boundary, name: "timestamp_granularities[]", value: "segment")
        if let language { body.appendMultipart(boundary: boundary, name: "language", value: language) }
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw SpeechAdapterError.apiError(status, String(data: data, encoding: .utf8) ?? "")
        }

        return parseVerboseJSON(data)
    }

    private func parseVerboseJSON(_ data: Data) -> [TranscribedSegment] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            // Fallback: treat as plain text
            if let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                return [TranscribedSegment(text: text, startOffset: 0, endOffset: 0)]
            }
            return []
        }

        // Parse segments array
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

        // Fallback: use top-level text
        if let text = json["text"] as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return [TranscribedSegment(text: text.trimmingCharacters(in: .whitespacesAndNewlines), startOffset: 0, endOffset: 0)]
        }

        return []
    }
}
