import Foundation
import AppKit

@Observable
final class Channel: Identifiable {
    let id = UUID()
    let name: String
    let app: RunningApp

    // Meeting audio (from the app)
    var isMeetingMuted = false
    var meetingLevel: Float = 0
    var meetingError: String?
    var useSystemAudio = false

    // Mic audio (your voice in this meeting)
    var isMicMuted = false
    var micLevel: Float = 0
    var micError: String?

    var transcript: [TranscriptEntry] = []
    var chatMessages: [ChatMessage] = []
    var isActive = true
    var sessionID: UUID?
    var recordingSegments: [RecordingSegment] = []

    var fullTranscriptText: String {
        let successful = transcript.filter { !$0.isFailed }
        let start = successful.first?.timestamp ?? Date()
        return successful.map { "[\($0.relativeTime(from: start))] \($0.speaker.label): \($0.text)" }.joined(separator: "\n")
    }

    static let globalAudioBundles = [
        "com.microsoft.teams2",
    ]

    init(name: String, app: RunningApp) {
        self.name = name
        self.app = app
        self.useSystemAudio = Self.globalAudioBundles.contains(where: { app.bundleID.hasPrefix($0) })
    }
}

struct RunningApp: Identifiable {
    let id: pid_t
    let name: String
    let bundleID: String
    let icon: NSImage?

    static func running() -> [RunningApp] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in
                guard let name = app.localizedName,
                      let bundleID = app.bundleIdentifier else { return nil }
                return RunningApp(
                    id: app.processIdentifier,
                    name: name,
                    bundleID: bundleID,
                    icon: app.icon
                )
            }
    }
}
