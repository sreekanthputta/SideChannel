import Foundation

struct TranscriptEntry: Identifiable {
    let id = UUID()
    let timestamp: Date
    var text: String
    let speaker: Speaker
    var error: String?
    var audioData: Data?

    var isFailed: Bool { error != nil }

    func relativeTime(from start: Date) -> String {
        let elapsed = Int(timestamp.timeIntervalSince(start))
        let h = elapsed / 3600
        let m = (elapsed % 3600) / 60
        let s = elapsed % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }

    func toSaved() -> SavedEntry {
        SavedEntry(timestamp: timestamp, text: text, speaker: speaker == .me ? "me" : "meeting")
    }
}

enum Speaker {
    case me
    case meeting

    var label: String {
        switch self {
        case .me: "You"
        case .meeting: "Meeting"
        }
    }

    var icon: String {
        switch self {
        case .me: "mic.fill"
        case .meeting: "person.2.fill"
        }
    }
}
