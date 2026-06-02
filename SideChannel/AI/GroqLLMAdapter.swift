import Foundation

struct GroqLLMAdapter: LLMAdapter {
    let name = "Groq"
    private let apiKey: String
    private let model: String
    private let url = URL(string: "https://api.groq.com/openai/v1/chat/completions")!

    init(apiKey: String, model: String = "llama-3.3-70b-versatile") {
        self.apiKey = apiKey
        self.model = model
    }

    func chat(messages: [LLMMessage]) async throws -> String {
        guard !apiKey.isEmpty else { throw LLMError.noCredentials }

        let body: [String: Any] = [
            "model": model,
            "messages": messages.map { ["role": $0.role, "content": $0.content] },
            "temperature": 0.3,
            "max_tokens": 1024
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw LLMError.apiError(status, String(data: data, encoding: .utf8) ?? "")
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw LLMError.apiError(0, "Invalid response format")
        }

        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
