import Foundation

struct TranscribedSegment: Sendable {
    let text: String
    let startOffset: TimeInterval // seconds from start of audio chunk
    let endOffset: TimeInterval
}

protocol SpeechAdapter: Sendable {
    var name: String { get }
    func transcribe(audioData: Data, language: String?) async throws -> [TranscribedSegment]
}

enum SpeechAdapterError: LocalizedError {
    case noCredentials
    case noNetwork
    case invalidResponse
    case authFailed(String)
    case apiError(Int, String)

    var errorDescription: String? {
        switch self {
        case .noCredentials: "API credentials not configured"
        case .noNetwork: "No network connection"
        case .invalidResponse: "Invalid API response"
        case .authFailed(let msg): "Auth failed: \(msg)"
        case .apiError(let code, let msg): "API error (\(code)): \(msg)"
        }
    }
}
