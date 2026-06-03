import Foundation
import SwiftUI

@Observable
final class ChannelManager {
    var channels: [Channel] = []
    let sessionStore = SessionStore()
    private let config: AppConfig
    private var appEngines: [UUID: AudioCaptureEngine] = [:]
    private var micEngines: [UUID: MicCaptureEngine] = [:]
    private var recordingEngines: [UUID: AudioRecordingEngine] = [:]
    private var channelWindows: [UUID: NSWindow] = [:]
    private var sessionWindows: [UUID: NSWindow] = [:]
    private var settingsWindow: NSWindow?
    private var teamsImportWindow: NSWindow?

    init(config: AppConfig) {
        self.config = config
        observeWake()
    }

    func reconfigureEngines() {
        let silenceMs = Int(config.silenceThreshold)
        let gate = Float(config.noiseGate)
        let padding = config.audioPadding
        for (_, engine) in appEngines {
            Task { await engine.configure(silenceMs: silenceMs, noiseGate: gate, padding: padding) }
        }
        for (_, engine) in micEngines {
            Task { await engine.configure(silenceMs: silenceMs, noiseGate: gate, padding: padding) }
        }
    }

    private func observeWake() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            self?.restartAllCaptures()
        }
    }

    private func restartAllCaptures() {
        Log.info("System woke — restarting all captures")
        for channel in channels where channel.isActive {
            Task {
                await appEngines[channel.id]?.stop()
                await micEngines[channel.id]?.stop()
            }
            appEngines.removeValue(forKey: channel.id)
            micEngines.removeValue(forKey: channel.id)
            startAppCapture(channel: channel)
            startMicCapture(channel: channel)
        }
    }

    func addAppChannel(app: RunningApp) {
        let channel = Channel(name: app.name, app: app)
        channels.append(channel)
        startRecording(channel: channel)
        startAppCapture(channel: channel)
        startMicCapture(channel: channel)
        openWindow(for: channel)
        Task { await config.warmupAdapters() }
    }

    func focusChannel(_ channel: Channel) {
        NSApp.activate(ignoringOtherApps: true)
        channelWindows[channel.id]?.makeKeyAndOrderFront(nil)
    }

    func removeChannel(_ channel: Channel) {
        guard channel.isActive else { return }
        channel.isActive = false

        let recorder = recordingEngines.removeValue(forKey: channel.id)
        Task {
            await appEngines[channel.id]?.stop()
            await micEngines[channel.id]?.stop()
            appEngines.removeValue(forKey: channel.id)
            micEngines.removeValue(forKey: channel.id)

            let recordingResult = await recorder?.stop()
            await MainActor.run {
                if !channel.transcript.isEmpty {
                    self.saveSession(from: channel, hasRecording: recordingResult != nil)
                }
            }
        }
        channelWindows[channel.id]?.close()
        channelWindows.removeValue(forKey: channel.id)
        channels.removeAll { $0.id == channel.id }
        updateActivationPolicy()
    }

    private func saveSession(from channel: Channel, hasRecording: Bool = false) {
        let savedTranscript = channel.transcript.filter { !$0.isFailed }.map { $0.toSaved() }
        let savedChat = channel.chatMessages.map { $0.toSaved() }

        if let existingID = channel.sessionID,
           let idx = sessionStore.sessions.firstIndex(where: { $0.id == existingID }) {
            sessionStore.sessions[idx].transcript = savedTranscript
            sessionStore.sessions[idx].chatMessages = savedChat
            if hasRecording { sessionStore.sessions[idx].hasRecording = true }
            sessionStore.sessions[idx].recordingSegments = channel.recordingSegments
            sessionStore.save(sessionStore.sessions[idx])
        } else {
            let formatter = DateFormatter()
            formatter.dateFormat = "MMM d, h:mm a"
            let name = "\(channel.name) — \(formatter.string(from: Date()))"
            let session = Session(
                id: channel.id,
                name: name,
                appName: channel.name,
                appBundleID: channel.app.bundleID,
                transcript: savedTranscript,
                chatMessages: savedChat,
                hasRecording: hasRecording,
                recordingSegments: channel.recordingSegments
            )
            sessionStore.save(session)
        }
    }

    func toggleSystemAudio(channel: Channel) {
        channel.useSystemAudio.toggle()
        Task {
            await appEngines[channel.id]?.stop()
            appEngines.removeValue(forKey: channel.id)
            startAppCapture(channel: channel)
        }
    }

    // Mute meeting audio — flush buffered audio first, then stop
    func toggleMeetingMute(channel: Channel) {
        if !channel.isMeetingMuted {
            // Muting: flush any buffered audio
            Task {
                if let engine = appEngines[channel.id] {
                    await engine.flushBuffer()
                }
            }
        }
        channel.isMeetingMuted.toggle()
    }

    // Mute mic — flush buffered audio first, then stop
    func toggleMicMute(channel: Channel) {
        if !channel.isMicMuted {
            // Muting: flush any buffered audio
            Task {
                if let engine = micEngines[channel.id] {
                    await engine.flushBuffer()
                }
            }
        }
        channel.isMicMuted.toggle()
    }

    func sendChat(channel: Channel, message: String) {
        channel.chatMessages.append(ChatMessage(role: .user, content: message))

        Task {
            guard let llm = config.makeLLMAdapter() else {
                channel.chatMessages.append(ChatMessage(role: .assistant, content: "LLM not configured. Check Settings."))
                return
            }

            let systemPrompt = """
            You are a meeting assistant. You have access to a live transcript of an ongoing conversation. \
            Lines marked [You] are the user speaking. Lines marked [Meeting] are other participants. \
            Answer questions about what's being discussed, suggest actions, and help the user stay informed. \
            Be concise and direct.

            TRANSCRIPT SO FAR:
            \(channel.fullTranscriptText)
            """

            let messages = [
                LLMMessage(role: "system", content: systemPrompt),
                LLMMessage(role: "user", content: message)
            ]

            let reply = ChatMessage(role: .assistant, content: "", isStreaming: true)
            await MainActor.run { channel.chatMessages.append(reply) }

            do {
                for try await token in llm.streamChat(messages: messages) {
                    await MainActor.run { reply.content += token }
                }
                await MainActor.run { reply.isStreaming = false }
            } catch {
                await MainActor.run {
                    if reply.content.isEmpty {
                        reply.content = "Error: \(error.localizedDescription)"
                    }
                    reply.isStreaming = false
                }
            }
        }
    }

    func showSettings() {
        NSApp.activate(ignoringOtherApps: true)

        if let window = settingsWindow {
            window.makeKeyAndOrderFront(nil)
            return
        }

        let view = SettingsView(config: config, onAudioChange: { [weak self] in self?.reconfigureEngines() })
        let hosting = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: hosting)
        window.title = "SideChannel Settings"
        window.styleMask = [.titled, .closable, .resizable]
        window.center()
        window.makeKeyAndOrderFront(nil)
        settingsWindow = window
    }

    func showTeamsImport() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        if let window = teamsImportWindow {
            window.makeKeyAndOrderFront(nil)
            return
        }

        let view = TeamsImportView(manager: self)
        let hosting = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: hosting)
        window.title = "Import Teams Meeting"
        window.styleMask = [.titled, .closable]
        window.setContentSize(NSSize(width: 400, height: 200))
        window.center()
        window.makeKeyAndOrderFront(nil)
        teamsImportWindow = window

        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            self?.teamsImportWindow = nil
            self?.updateActivationPolicy()
        }
    }

    func closeTeamsImport() {
        teamsImportWindow?.close()
    }

    // MARK: - Sessions

    func openSession(_ session: Session) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        if let window = sessionWindows[session.id] {
            window.makeKeyAndOrderFront(nil)
            return
        }

        let view = SessionWindow(manager: self, sessionID: session.id)
        let hosting = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: hosting)
        window.title = session.name
        window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
        window.setContentSize(NSSize(width: 700, height: 500))
        window.center()
        window.makeKeyAndOrderFront(nil)
        sessionWindows[session.id] = window

        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            self?.sessionWindows.removeValue(forKey: session.id)
            self?.updateActivationPolicy()
        }
    }

    func resumeSession(_ session: Session) {
        guard let app = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleIdentifier == session.appBundleID
        }) else {
            Log.error("Cannot resume: \(session.appName) not running")
            return
        }

        let runningApp = RunningApp(
            id: app.processIdentifier,
            name: session.appName,
            bundleID: session.appBundleID,
            icon: app.icon
        )

        // Close session window, open as live channel
        sessionWindows[session.id]?.close()
        sessionWindows.removeValue(forKey: session.id)

        let channel = Channel(name: session.appName, app: runningApp)
        channel.sessionID = session.id
        channel.recordingSegments = session.recordingSegments
        channel.transcript = session.transcript.map {
            TranscriptEntry(timestamp: $0.timestamp, text: $0.text, speaker: $0.speakerEnum)
        }
        channel.chatMessages = session.chatMessages.map {
            ChatMessage(role: $0.role == "user" ? .user : .assistant, content: $0.content)
        }
        channels.append(channel)
        startRecording(channel: channel)
        startAppCapture(channel: channel)
        startMicCapture(channel: channel)
        openWindow(for: channel)
    }


    func importTeamsMeeting(url: String) async throws {
        let importer = TeamsImporter()
        let result = try await importer.fetchTranscript(url: url)

        let session = Session(
            name: result.name,
            appName: "Microsoft Teams",
            appBundleID: "com.microsoft.teams2",
            transcript: result.entries
        )

        await MainActor.run {
            sessionStore.save(session)
            openSession(session)
        }
    }

    func sendSessionChat(sessionID: UUID, message: String) {
        guard let idx = sessionStore.sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        sessionStore.sessions[idx].chatMessages.append(SavedChat(role: "user", content: message))

        Task {
            guard let llm = config.makeLLMAdapter() else {
                await MainActor.run {
                    if let i = sessionStore.sessions.firstIndex(where: { $0.id == sessionID }) {
                        sessionStore.sessions[i].chatMessages.append(SavedChat(role: "assistant", content: "LLM not configured. Check Settings."))
                    }
                }
                return
            }

            let entries = sessionStore.sessions[idx].transcript
            let start = entries.first?.timestamp ?? Date()
            let transcriptText = entries.map {
                "[\($0.relativeTime(from: start))] \($0.speakerEnum.label): \($0.text)"
            }.joined(separator: "\n")

            let systemPrompt = """
            You are a meeting assistant. You have access to a transcript of a conversation. \
            Lines marked [You] are the user speaking. Lines marked [Meeting] are other participants. \
            Answer questions about what was discussed, suggest actions, and help the user. \
            Be concise and direct.

            TRANSCRIPT:
            \(transcriptText)
            """

            let chatHistory = sessionStore.sessions[idx].chatMessages
                .filter { !$0.content.isEmpty }
                .map { LLMMessage(role: $0.role, content: $0.content) }
            let messages = [LLMMessage(role: "system", content: systemPrompt)] + chatHistory

            let replyChat = SavedChat(role: "assistant", content: "")
            let replyID = replyChat.id
            await MainActor.run {
                if let i = sessionStore.sessions.firstIndex(where: { $0.id == sessionID }) {
                    sessionStore.sessions[i].chatMessages.append(replyChat)
                }
            }

            do {
                var accumulated = ""
                for try await token in llm.streamChat(messages: messages) {
                    accumulated += token
                    let current = accumulated
                    await MainActor.run {
                        if let i = sessionStore.sessions.firstIndex(where: { $0.id == sessionID }),
                           let j = sessionStore.sessions[i].chatMessages.firstIndex(where: { $0.id == replyID }) {
                            sessionStore.sessions[i].chatMessages[j] = SavedChat(id: replyID, role: "assistant", content: current)
                        }
                    }
                }
                await MainActor.run {
                    if let i = sessionStore.sessions.firstIndex(where: { $0.id == sessionID }) {
                        sessionStore.save(sessionStore.sessions[i])
                    }
                }
            } catch {
                await MainActor.run {
                    if let i = sessionStore.sessions.firstIndex(where: { $0.id == sessionID }),
                       let j = sessionStore.sessions[i].chatMessages.firstIndex(where: { $0.id == replyID }) {
                        let msg = sessionStore.sessions[i].chatMessages[j].content.isEmpty
                            ? "Error: \(error.localizedDescription)"
                            : sessionStore.sessions[i].chatMessages[j].content
                        sessionStore.sessions[i].chatMessages[j] = SavedChat(id: replyID, role: "assistant", content: msg)
                    }
                }
            }
        }
    }

    // MARK: - Private

    private func startRecording(channel: Channel) {
        let sessionID = channel.sessionID ?? channel.id
        let existingLength: Int
        if channel.sessionID != nil {
            let url = sessionStore.recordingURL(for: sessionID)
            let fileSize = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            existingLength = max(0, fileSize - 44)
        } else {
            existingLength = 0
        }

        let recorder = AudioRecordingEngine()
        recordingEngines[channel.id] = recorder
        Task {
            do {
                let startTime = try await recorder.start(sessionID: sessionID, existingLength: existingLength)
                await MainActor.run {
                    channel.recordingSegments.append(RecordingSegment(wallClockStart: startTime, audioByteOffset: existingLength))
                }
                Log.info("Recording started for [\(channel.name)] → \(sessionID.uuidString).wav")
            } catch {
                Log.error("Recording start failed: \(error)")
            }
        }
    }

    private func startAppCapture(channel: Channel) {
        let engine = AudioCaptureEngine()
        appEngines[channel.id] = engine

        Task {
            await engine.configure(silenceMs: Int(config.silenceThreshold), noiseGate: Float(config.noiseGate), padding: config.audioPadding)
            await engine.setCallbacks(
                onLevel: { level in
                    Task { @MainActor in
                        channel.meetingLevel = level
                        if channel.meetingError != nil { channel.meetingError = nil }
                    }
                },
                onChunk: { [weak self] chunk in
                    guard let self, !channel.isMeetingMuted else { return }
                    Task { await self.recordingEngines[channel.id]?.writeChunk(chunk) }
                    self.transcribe(chunk: chunk, channel: channel, speaker: .meeting)
                }
            )

            do {
                if channel.useSystemAudio {
                    try await engine.startSystemCaptureExcluding(allExcept: channel.app.bundleID)
                } else {
                    try await engine.startAppCapture(pid: channel.app.id, bundleID: channel.app.bundleID)
                }
                await MainActor.run { channel.meetingError = nil }
                Log.info("App capture started for [\(channel.name)] (system=\(channel.useSystemAudio))")
            } catch {
                let msg = error.localizedDescription
                await MainActor.run { channel.meetingError = msg }
                Log.error("App capture error: \(error)")
            }
        }
    }

    private func startMicCapture(channel: Channel) {
        let engine = MicCaptureEngine()
        micEngines[channel.id] = engine

        Task {
            await engine.configure(silenceMs: Int(config.silenceThreshold), noiseGate: Float(config.noiseGate), padding: config.audioPadding)
            await engine.setCallbacks(
                onLevel: { level in
                    Task { @MainActor in
                        channel.micLevel = level
                        if channel.micError != nil { channel.micError = nil }
                    }
                },
                onChunk: { [weak self] chunk in
                    guard let self, !channel.isMicMuted else { return }
                    Task { await self.recordingEngines[channel.id]?.writeChunk(chunk) }
                    self.transcribe(chunk: chunk, channel: channel, speaker: .me)
                }
            )

            do {
                try await engine.start()
                await MainActor.run { channel.micError = nil }
                Log.info("Mic capture started for [\(channel.name)]")
            } catch {
                let msg = error.localizedDescription
                await MainActor.run { channel.micError = msg }
                Log.error("Mic capture error: \(error)")
            }
        }
    }

    private func transcribe(chunk: AudioChunk, channel: Channel, speaker: Speaker) {
        // Skip chunks that are too short (< 0.4s) or too quiet to contain speech
        let headerSize = 44
        let pcmBytes = chunk.data.count - headerSize
        let duration = Double(pcmBytes) / (16000 * 2) // 16kHz, 16-bit mono
        if duration < 0.4 {
            Log.info("Skipping chunk: too short (\(String(format: "%.1f", duration))s)")
            return
        }
        if !chunkHasSpeech(chunk.data) {
            Log.info("Skipping chunk: below speech threshold")
            return
        }

        Task {
            guard let adapter = config.makeSpeechAdapter() else {
                Log.error("No speech adapter configured")
                return
            }
            Log.info("Transcribing \(chunk.data.count) bytes [\(speaker.label)] via \(adapter.name)")
            do {
                let segments = try await adapter.transcribe(audioData: chunk.data, language: config.language)
                if segments.isEmpty {
                    Log.info("Whisper returned empty segments")
                } else {
                    let entries = segments.map { seg in
                        let absoluteTime = chunk.startTime.addingTimeInterval(seg.startOffset)
                        return TranscriptEntry(timestamp: absoluteTime, text: seg.text, speaker: speaker)
                    }
                    Log.info("[\(speaker.label)] \(entries.count) segments, first: \"\(entries.first?.text.prefix(80) ?? "")\"")
                    await MainActor.run {
                        channel.transcript.append(contentsOf: entries)
                        channel.transcript.sort { $0.timestamp < $1.timestamp }
                    }
                }
            } catch {
                Log.error("Transcription failed: \(error)")
                let failed = TranscriptEntry(
                    timestamp: chunk.startTime,
                    text: error.localizedDescription,
                    speaker: speaker,
                    error: error.localizedDescription,
                    audioData: chunk.data
                )
                await MainActor.run {
                    channel.transcript.append(failed)
                    channel.transcript.sort { $0.timestamp < $1.timestamp }
                }
            }
        }
    }

    func retryTranscription(channel: Channel, entryID: UUID) {
        guard let idx = channel.transcript.firstIndex(where: { $0.id == entryID }),
              let audioData = channel.transcript[idx].audioData else { return }
        let speaker = channel.transcript[idx].speaker
        let timestamp = channel.transcript[idx].timestamp

        // Remove failed entry
        channel.transcript.remove(at: idx)

        Task {
            guard let adapter = config.makeSpeechAdapter() else { return }
            do {
                let segments = try await adapter.transcribe(audioData: audioData, language: config.language)
                let entries = segments.map { seg in
                    TranscriptEntry(timestamp: timestamp.addingTimeInterval(seg.startOffset), text: seg.text, speaker: speaker)
                }
                guard !entries.isEmpty else { return }
                await MainActor.run {
                    channel.transcript.append(contentsOf: entries)
                    channel.transcript.sort { $0.timestamp < $1.timestamp }
                }
            } catch {
                let failed = TranscriptEntry(
                    timestamp: timestamp,
                    text: error.localizedDescription,
                    speaker: speaker,
                    error: error.localizedDescription,
                    audioData: audioData
                )
                await MainActor.run {
                    channel.transcript.append(failed)
                    channel.transcript.sort { $0.timestamp < $1.timestamp }
                }
            }
        }
    }

    private func chunkHasSpeech(_ wavData: Data) -> Bool {
        let headerSize = 44
        guard wavData.count > headerSize else { return false }

        let pcm = wavData.dropFirst(headerSize)
        let sampleCount = pcm.count / 2
        guard sampleCount > 0 else { return false }

        // Compute RMS of the PCM samples
        var sumSquares: Double = 0
        pcm.withUnsafeBytes { ptr in
            let samples = ptr.bindMemory(to: Int16.self)
            for i in 0..<sampleCount {
                let normalized = Double(samples[i]) / Double(Int16.max)
                sumSquares += normalized * normalized
            }
        }
        let rms = Float(sqrt(sumSquares / Double(sampleCount)))

        // Chunk must have RMS above 2x the noise gate to be considered speech
        return rms > Float(config.noiseGate) * 2
    }

    private func openWindow(for channel: Channel) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        let view = ChannelWindow(
            channel: channel,
            onChat: { [weak self] ch, msg in self?.sendChat(channel: ch, message: msg) },
            onMeetingMute: { [weak self] in self?.toggleMeetingMute(channel: channel) },
            onMicMute: { [weak self] in self?.toggleMicMute(channel: channel) },
            onSystemAudio: { [weak self] in self?.toggleSystemAudio(channel: channel) },
            onRetry: { [weak self] id in self?.retryTranscription(channel: channel, entryID: id) },
            onClose: { [weak self] in self?.removeChannel(channel) }
        )

        let hosting = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: hosting)
        window.title = "SideChannel — \(channel.name)"
        window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
        window.setContentSize(NSSize(width: 700, height: 500))
        window.center()
        window.makeKeyAndOrderFront(nil)
        channelWindows[channel.id] = window

        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            guard let self, self.channelWindows[channel.id] != nil else { return }
            self.channelWindows.removeValue(forKey: channel.id)
            self.removeChannel(channel)
        }
    }

    private func updateActivationPolicy() {
        if channelWindows.isEmpty && sessionWindows.isEmpty {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
