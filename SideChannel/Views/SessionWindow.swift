import SwiftUI
import UniformTypeIdentifiers

struct SessionWindow: View {
    @Bindable var manager: ChannelManager
    let sessionID: UUID
    @State private var chatInput = ""
    @State private var isEditingName = false
    @State private var editedName = ""
    @State private var playback: AudioPlaybackEngine?

    private var session: Session? {
        manager.sessionStore.sessions.first { $0.id == sessionID }
    }

    private var highlightedEntryID: UUID? {
        guard let playback, playback.state != .stopped,
              let session,
              let date = playback.currentDate(segments: session.recordingSegments) else { return nil }
        return session.transcript.last(where: { $0.timestamp <= date })?.id
    }

    var body: some View {
        if let session {
            VStack(spacing: 0) {
                headerView(session)
                if let playback {
                    AudioPlayerView(playback: playback)
                }
                Divider()
                HSplitView {
                    SessionTranscriptView(
                        entries: session.transcript,
                        highlightedID: highlightedEntryID,
                        useElapsedTime: !session.hasRecording && session.appBundleID == "com.microsoft.teams2",
                        onEntryTap: { entry in
                            playback?.seekToEntry(entry, segments: session.recordingSegments)
                            if playback?.state == .stopped { playback?.play() }
                        }
                    )
                    .frame(minWidth: 250)
                    sessionChatView(session)
                        .frame(minWidth: 250)
                }
            }
            .frame(minWidth: 600, minHeight: 400)
            .onAppear { loadPlayback(session) }
        } else {
            Text("Session not found")
                .frame(minWidth: 600, minHeight: 400)
        }
    }

    private func loadPlayback(_ session: Session) {
        guard session.hasRecording else { return }
        let url = manager.sessionStore.recordingURL(for: session.id)
        playback = AudioPlaybackEngine(fileURL: url)
    }

    @ViewBuilder
    private func headerView(_ session: Session) -> some View {
        HStack(spacing: 12) {
            if isEditingName {
                TextField("Name", text: $editedName)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 220)
                    .onSubmit {
                        manager.sessionStore.rename(id: sessionID, name: editedName)
                        isEditingName = false
                    }
            } else {
                Text(session.name)
                    .font(.headline)
                    .lineLimit(1)

                Button {
                    editedName = session.name
                    isEditingName = true
                } label: {
                    Image(systemName: "pencil")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Spacer()

            Button {
                exportTranscript(session)
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                manager.resumeSession(session)
            } label: {
                Label("Resume", systemImage: "record.circle")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(.green)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    @State private var isChatAtBottom = true

    @ViewBuilder
    private func sessionChatView(_ session: Session) -> some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(session.chatMessages) { msg in
                            SessionChatBubble(message: msg)
                                .id(msg.id)
                        }
                        Color.clear.frame(height: 1).id("session-chat-bottom")
                            .onAppear { isChatAtBottom = true }
                            .onDisappear { isChatAtBottom = false }
                    }
                    .padding()
                }
                .onChange(of: session.chatMessages.count) { _, _ in
                    guard isChatAtBottom else { return }
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo("session-chat-bottom", anchor: .bottom)
                    }
                }
                .onChange(of: session.chatMessages.last?.content) { _, _ in
                    guard isChatAtBottom else { return }
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo("session-chat-bottom", anchor: .bottom)
                    }
                }
            }

            Divider()

            HStack(spacing: 8) {
                TextField("Ask anything...", text: $chatInput)
                    .textFieldStyle(.plain)
                    .onSubmit { send() }

                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                        .foregroundColor(.accentColor)
                }
                .buttonStyle(.plain)
                .disabled(chatInput.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }

    private func send() {
        let text = chatInput.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        chatInput = ""
        manager.sendSessionChat(sessionID: sessionID, message: text)
    }

    private func exportTranscript(_ session: Session) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType.plainText]
        panel.nameFieldStringValue = "\(session.name).txt"

        guard panel.runModal() == .OK, let url = panel.url else { return }

        let start = session.transcript.first?.timestamp ?? Date()
        let text = session.transcript.map { entry in
            "[\(entry.relativeTime(from: start))] \(entry.speakerEnum.label): \(entry.text)"
        }.joined(separator: "\n")

        try? text.write(to: url, atomically: true, encoding: .utf8)
    }
}

struct SessionTranscriptView: View {
    let entries: [SavedEntry]
    var highlightedID: UUID? = nil
    var useElapsedTime: Bool = false
    var onEntryTap: ((SavedEntry) -> Void)? = nil
    @State private var isAtBottom = true

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "h:mm:ss a"
        return f
    }()

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(entries) { entry in
                        HStack(alignment: .top, spacing: 8) {
                            Text(useElapsedTime ? entry.relativeTime(from: entries.first?.timestamp ?? entry.timestamp) : Self.timeFormatter.string(from: entry.timestamp))
                                .font(.caption)
                                .fontDesign(.monospaced)
                                .foregroundStyle(.tertiary)
                                .frame(width: 72, alignment: .trailing)

                            Image(systemName: entry.speakerEnum.icon)
                                .foregroundStyle(entry.speaker == "me" ? .blue : .orange)
                                .frame(width: 16)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.speakerEnum.label)
                                    .font(.caption2)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(entry.speaker == "me" ? .blue : .orange)
                                Text(entry.text)
                                    .textSelection(.enabled)
                            }
                        }
                        .padding(.vertical, 2)
                        .padding(.horizontal, 4)
                        .background(entry.id == highlightedID ? Color.accentColor.opacity(0.12) : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .contentShape(Rectangle())
                        .onTapGesture { onEntryTap?(entry) }
                        .id(entry.id)
                    }
                    Color.clear.frame(height: 1).id("session-transcript-bottom")
                        .onAppear { isAtBottom = true }
                        .onDisappear { isAtBottom = false }
                }
                .padding()
            }
            .onChange(of: entries.count) { _, _ in
                guard isAtBottom else { return }
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("session-transcript-bottom", anchor: .bottom)
                }
            }
            .onChange(of: highlightedID) { _, newID in
                guard let newID, isAtBottom else { return }
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo(newID, anchor: .center)
                }
            }
        }
    }
}

struct SessionChatBubble: View {
    let message: SavedChat

    var body: some View {
        HStack {
            if message.role == "user" { Spacer(minLength: 40) }

            Group {
                if message.role == "assistant",
                   let attributed = try? AttributedString(markdown: message.content, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
                    Text(attributed)
                } else {
                    Text(message.content)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(message.role == "user" ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .textSelection(.enabled)

            if message.role != "user" { Spacer(minLength: 40) }
        }
    }
}
