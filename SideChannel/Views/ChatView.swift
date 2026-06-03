import SwiftUI

struct ChatView: View {
    @Bindable var channel: Channel
    let onSend: (String) -> Void
    @State private var input = ""
    @State private var isAtBottom = true

    var body: some View {
        VStack(spacing: 0) {
            // Quick actions
            HStack(spacing: 8) {
                QuickButton(label: "Brief me") { onSend("Brief me on what's been discussed so far.") }
                QuickButton(label: "Last 5 min") { onSend("Summarize the last 5 minutes.") }
                QuickButton(label: "Action items") { onSend("What are the action items from this conversation?") }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)

            Divider()

            // Messages
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(channel.chatMessages) { msg in
                            ChatBubble(message: msg)
                                .id(msg.id)
                        }
                        Color.clear.frame(height: 1).id("chat-bottom")
                            .onAppear { isAtBottom = true }
                            .onDisappear { isAtBottom = false }
                    }
                    .padding()
                }
                .onChange(of: channel.chatMessages.count) {
                    guard isAtBottom else { return }
                    scrollToBottom(proxy: proxy)
                }
                .onChange(of: channel.chatMessages.last?.content) {
                    guard isAtBottom else { return }
                    scrollToBottom(proxy: proxy)
                }
            }

            Divider()

            // Input
            HStack(spacing: 8) {
                TextField("Ask anything...", text: $input)
                    .textFieldStyle(.plain)
                    .onSubmit { send() }

                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                }
                .buttonStyle(.plain)
                .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding()
        }
    }

    private func send() {
        let text = input.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        input = ""
        onSend(text)
    }

    private func scrollToBottom(proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) {
            proxy.scrollTo("chat-bottom", anchor: .bottom)
        }
    }
}

struct QuickButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(label, action: action)
            .font(.caption)
            .buttonStyle(.bordered)
            .controlSize(.small)
    }
}

struct ChatBubble: View {
    @Bindable var message: ChatMessage

    var body: some View {
        HStack {
            if message.role == .user { Spacer(minLength: 40) }

            VStack(alignment: .leading, spacing: 4) {
                if message.role == .assistant, let attributed = try? AttributedString(markdown: message.content, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
                    Text(attributed)
                        .font(.body)
                        .textSelection(.enabled)
                } else {
                    Text(message.content)
                        .font(.body)
                        .textSelection(.enabled)
                }

                if message.isStreaming {
                    ProgressView()
                        .controlSize(.mini)
                        .padding(.top, 2)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(message.role == .user ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 12))

            if message.role == .assistant { Spacer(minLength: 40) }
        }
    }
}
