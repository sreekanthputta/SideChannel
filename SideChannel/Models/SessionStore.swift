import Foundation

@Observable
final class SessionStore {
    var sessions: [Session] = []

    private let dir: URL
    private let recordingsDir: URL

    init() {
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".sidechannel")
        dir = base.appendingPathComponent("sessions")
        recordingsDir = base.appendingPathComponent("recordings")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: recordingsDir, withIntermediateDirectories: true)
        loadAll()
    }

    func recordingURL(for sessionID: UUID) -> URL {
        recordingsDir.appendingPathComponent("\(sessionID.uuidString).wav")
    }

    func loadAll() {
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        sessions = files
            .filter { $0.pathExtension == "json" }
            .compactMap { url -> Session? in
                guard let data = try? Data(contentsOf: url) else { return nil }
                do {
                    return try decoder.decode(Session.self, from: data)
                } catch {
                    Log.error("Session decode failed \(url.lastPathComponent): \(error)")
                    return nil
                }
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func save(_ session: Session) {
        if let idx = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[idx] = session
        } else {
            sessions.insert(session, at: 0)
        }
        persist(session)
    }

    func rename(id: UUID, name: String) {
        guard let idx = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[idx].name = name
        persist(sessions[idx])
    }

    func delete(id: UUID) {
        sessions.removeAll { $0.id == id }
        let file = dir.appendingPathComponent("\(id.uuidString).json")
        try? FileManager.default.removeItem(at: file)
        let recording = recordingURL(for: id)
        try? FileManager.default.removeItem(at: recording)
    }

    private func persist(_ session: Session) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(session) else {
            Log.error("Failed to encode session \(session.name)")
            return
        }
        let file = dir.appendingPathComponent("\(session.id.uuidString).json")
        do {
            try data.write(to: file)
            Log.info("Saved session: \(session.name) (\(session.transcript.count) entries)")
        } catch {
            Log.error("Failed to write session: \(error)")
        }
    }
}
