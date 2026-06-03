import Foundation

extension Date {
    var relativeString: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: self, relativeTo: Date())
    }
}

struct Session: Identifiable, Codable {
    let id: UUID
    var name: String
    let appName: String
    let appBundleID: String
    let createdAt: Date
    var transcript: [SavedEntry]
    var chatMessages: [SavedChat]

    init(id: UUID = UUID(), name: String, appName: String, appBundleID: String, createdAt: Date = Date(), transcript: [SavedEntry] = [], chatMessages: [SavedChat] = []) {
        self.id = id
        self.name = name
        self.appName = appName
        self.appBundleID = appBundleID
        self.createdAt = createdAt
        self.transcript = transcript
        self.chatMessages = chatMessages
    }
}

struct SavedEntry: Identifiable, Codable {
    let id: UUID
    let timestamp: Date
    let text: String
    let speaker: String

    init(id: UUID = UUID(), timestamp: Date, text: String, speaker: String) {
        self.id = id
        self.timestamp = timestamp
        self.text = text
        self.speaker = speaker
    }

    var speakerEnum: Speaker {
        speaker == "me" ? .me : .meeting
    }

    var timeString: String {
        Self.formatter.string(from: timestamp)
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()
}

struct SavedChat: Identifiable, Codable {
    let id: UUID
    let role: String
    let content: String
    let timestamp: Date

    init(id: UUID = UUID(), role: String, content: String, timestamp: Date = Date()) {
        self.id = id
        self.role = role
        self.content = content
        self.timestamp = timestamp
    }
}
