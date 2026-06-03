import Foundation

struct TranscriptEntry: Identifiable {
    let id = UUID()
    let timestamp: Date
    let text: String
    let speaker: Speaker

    var timeString: String {
        Self.formatter.string(from: timestamp)
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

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
