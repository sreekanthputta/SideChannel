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
    var hasRecording: Bool
    var recordingSegments: [RecordingSegment]

    init(id: UUID = UUID(), name: String, appName: String, appBundleID: String, createdAt: Date = Date(), transcript: [SavedEntry] = [], chatMessages: [SavedChat] = [], hasRecording: Bool = false, recordingSegments: [RecordingSegment] = []) {
        self.id = id
        self.name = name
        self.appName = appName
        self.appBundleID = appBundleID
        self.createdAt = createdAt
        self.transcript = transcript
        self.chatMessages = chatMessages
        self.hasRecording = hasRecording
        self.recordingSegments = recordingSegments
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        appName = try c.decode(String.self, forKey: .appName)
        appBundleID = try c.decode(String.self, forKey: .appBundleID)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        transcript = try c.decode([SavedEntry].self, forKey: .transcript)
        chatMessages = try c.decode([SavedChat].self, forKey: .chatMessages)
        hasRecording = try c.decodeIfPresent(Bool.self, forKey: .hasRecording) ?? false
        recordingSegments = try c.decodeIfPresent([RecordingSegment].self, forKey: .recordingSegments) ?? []
    }

    func audioSeconds(for entry: SavedEntry) -> TimeInterval? {
        guard let segment = recordingSegments.last(where: { entry.timestamp >= $0.wallClockStart }) else { return nil }
        let offsetInSegment = entry.timestamp.timeIntervalSince(segment.wallClockStart)
        let segmentAudioStart = Double(segment.audioByteOffset) / 32000.0
        return segmentAudioStart + offsetInSegment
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

    func relativeTime(from start: Date) -> String {
        let elapsed = max(0, Int(timestamp.timeIntervalSince(start)))
        let h = elapsed / 3600
        let m = (elapsed % 3600) / 60
        let s = elapsed % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }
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
