import Foundation

@Observable
final class ChatMessage: Identifiable {
    let id = UUID()
    let role: Role
    var content: String
    var isStreaming = false
    let timestamp = Date()

    enum Role {
        case user
        case assistant
    }

    init(role: Role, content: String, isStreaming: Bool = false) {
        self.role = role
        self.content = content
        self.isStreaming = isStreaming
    }

    func toSaved() -> SavedChat {
        SavedChat(role: role == .user ? "user" : "assistant", content: content, timestamp: timestamp)
    }
}
