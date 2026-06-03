import Foundation

protocol LLMAdapter: Sendable {
    var name: String { get }
    func chat(messages: [LLMMessage]) async throws -> String
    func streamChat(messages: [LLMMessage]) -> AsyncThrowingStream<String, Error>
}

struct LLMMessage: Sendable {
    let role: String // "system", "user", "assistant"
    let content: String
}

enum LLMError: LocalizedError {
    case noCredentials
    case apiError(Int, String)

    var errorDescription: String? {
        switch self {
        case .noCredentials: "LLM credentials not configured"
        case .apiError(let code, let msg): "LLM error (\(code)): \(msg)"
        }
    }
}
