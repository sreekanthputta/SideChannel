import Foundation

@Observable
final class SessionStore {
    var sessions: [Session] = []

    private let dir: URL

    init() {
        dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".sidechannel/sessions")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        loadAll()
    }

    func loadAll() {
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        sessions = files
            .filter { $0.pathExtension == "json" }
            .compactMap { url -> Session? in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? JSONDecoder().decode(Session.self, from: data)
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
    }

    private func persist(_ session: Session) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(session) else { return }
        let file = dir.appendingPathComponent("\(session.id.uuidString).json")
        try? data.write(to: file)
    }
}
