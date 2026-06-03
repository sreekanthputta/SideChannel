import Foundation

enum TeamsImportError: LocalizedError {
    case pythonNotFound
    case scriptFailed(String)
    case noTranscript
    case parseError(String)
    case timeout

    var errorDescription: String? {
        switch self {
        case .pythonNotFound: "Python environment not found. Check ~/Downloads/randomAIExperiments/teamsTranscriptDownload/venv/"
        case .scriptFailed(let msg): "Script failed: \(msg)"
        case .noTranscript: "No transcript captured from the recording"
        case .parseError(let msg): "Failed to parse transcript: \(msg)"
        case .timeout: "Import timed out after 3 minutes"
        }
    }
}

struct TeamsImportResult {
    let name: String
    let entries: [SavedEntry]
}

final class TeamsImporter: Sendable {
    private let home = FileManager.default.homeDirectoryForCurrentUser.path
    private var pythonPath: String { "\(home)/Downloads/randomAIExperiments/teamsTranscriptDownload/venv/bin/python3" }
    private var scriptPath: String { "\(home)/Downloads/randomAIExperiments/teamsTranscriptDownload/auto_transcript.py" }
    private var scriptDir: String { "\(home)/Downloads/randomAIExperiments/teamsTranscriptDownload" }

    func fetchTranscript(url: String) async throws -> TeamsImportResult {
        guard FileManager.default.fileExists(atPath: pythonPath) else {
            throw TeamsImportError.pythonNotFound
        }

        let outputPath = NSTemporaryDirectory() + "sidechannel_import_\(UUID().uuidString).json"
        defer { try? FileManager.default.removeItem(atPath: outputPath) }

        try await runScript(url: url, outputPath: outputPath)

        guard FileManager.default.fileExists(atPath: outputPath) else {
            throw TeamsImportError.noTranscript
        }

        let data = try Data(contentsOf: URL(fileURLWithPath: outputPath))
        guard !data.isEmpty else {
            throw TeamsImportError.noTranscript
        }

        let entries = try parseTranscriptJSON(data: data)
        guard !entries.isEmpty else {
            throw TeamsImportError.noTranscript
        }

        let name = parseMeetingName(from: url)
        return TeamsImportResult(name: name, entries: entries)
    }

    private func runScript(url: String, outputPath: String) async throws {
        let pythonPath = self.pythonPath
        let scriptPath = self.scriptPath
        let scriptDir = self.scriptDir

        Log.info("TeamsImport: python=\(pythonPath) script=\(scriptPath)")
        Log.info("TeamsImport: url=\(url.prefix(80))...")
        Log.info("TeamsImport: output=\(outputPath)")

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: pythonPath)
            process.arguments = [scriptPath, url, "-o", outputPath]
            process.currentDirectoryURL = URL(fileURLWithPath: scriptDir)
            let venvBin = URL(fileURLWithPath: pythonPath).deletingLastPathComponent().path
            process.environment = [
                "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
                "PATH": "\(venvBin):/usr/local/bin:/usr/bin:/bin",
                "VIRTUAL_ENV": URL(fileURLWithPath: pythonPath).deletingLastPathComponent().deletingLastPathComponent().path,
                "LANG": "en_US.UTF-8",
            ]

            let stderrPipe = Pipe()
            let stdoutPipe = Pipe()
            process.standardError = stderrPipe
            process.standardOutput = stdoutPipe

            let didTimeout = NSLock()
            var timedOut = false

            let timer = DispatchSource.makeTimerSource(queue: .global())
            timer.schedule(deadline: .now() + 180)
            timer.setEventHandler {
                didTimeout.lock()
                timedOut = true
                didTimeout.unlock()
                process.terminate()
            }
            timer.resume()

            process.terminationHandler = { proc in
                timer.cancel()
                let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                let stderrStr = String(data: stderrData, encoding: .utf8) ?? ""
                let stdoutStr = String(data: stdoutData, encoding: .utf8) ?? ""

                Log.info("TeamsImport: exit=\(proc.terminationStatus) stdout=\(stdoutStr.prefix(200))")
                if !stderrStr.isEmpty { Log.error("TeamsImport stderr: \(stderrStr.prefix(500))") }

                didTimeout.lock()
                let wasTimeout = timedOut
                didTimeout.unlock()

                if wasTimeout {
                    continuation.resume(throwing: TeamsImportError.timeout)
                } else if proc.terminationStatus != 0 {
                    let msg = stderrStr.isEmpty ? stdoutStr : stderrStr
                    continuation.resume(throwing: TeamsImportError.scriptFailed(msg))
                } else {
                    continuation.resume()
                }
            }

            do {
                try process.run()
            } catch {
                timer.cancel()
                continuation.resume(throwing: TeamsImportError.scriptFailed(error.localizedDescription))
            }
        }
    }

    private func parseTranscriptJSON(data: Data) throws -> [SavedEntry] {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawEntries = json["entries"] as? [[String: Any]] else {
            throw TeamsImportError.parseError("Expected JSON with 'entries' array")
        }

        let baseDate = Date()
        var entries: [SavedEntry] = []

        for raw in rawEntries {
            let text = raw["text"] as? String ?? ""
            guard !text.isEmpty else { continue }

            let speaker = raw["speakerDisplayName"] as? String
                ?? raw["speakerName"] as? String
                ?? raw["speaker"] as? String
                ?? "Unknown"
            let displayText = "\(speaker): \(text)"

            var offset: TimeInterval = 0
            if let timeStr = raw["startOffset"] as? String {
                offset = parseTimeString(timeStr)
            } else if let ms = raw["startOffset"] as? Double {
                offset = ms / 1000.0
            } else if let ms = raw["startOffset"] as? Int {
                offset = Double(ms) / 1000.0
            }

            let timestamp = baseDate.addingTimeInterval(offset)
            entries.append(SavedEntry(timestamp: timestamp, text: displayText, speaker: speaker))
        }

        return entries
    }

    private func parseTimeString(_ str: String) -> TimeInterval {
        let parts = str.split(separator: ":")
        guard parts.count >= 2 else { return 0 }
        let hours = Double(parts[0]) ?? 0
        let minutes = Double(parts[1]) ?? 0
        let seconds = parts.count > 2 ? (Double(parts[2]) ?? 0) : 0
        return hours * 3600 + minutes * 60 + seconds
    }

    private func parseMeetingName(from url: String) -> String {
        if let range = url.range(of: "Recordings/", options: .caseInsensitive) ??
                       url.range(of: "Recordings%2F", options: .caseInsensitive) {
            var nameStr = String(url[range.upperBound...])
            if let q = nameStr.firstIndex(of: "?") { nameStr = String(nameStr[..<q]) }
            if let q = nameStr.firstIndex(of: "&") { nameStr = String(nameStr[..<q]) }
            nameStr = nameStr.removingPercentEncoding ?? nameStr
            nameStr = nameStr.replacingOccurrences(of: ".mp4", with: "")
            nameStr = nameStr.replacingOccurrences(of: "-Meeting Recording", with: "")
            if !nameStr.isEmpty { return nameStr }
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d, h:mm a"
        return "Teams Import — \(formatter.string(from: Date()))"
    }
}
